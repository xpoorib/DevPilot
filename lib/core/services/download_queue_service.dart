/// The unified installation queue.
///
/// Jobs are persisted before they run, executed with bounded concurrency, and
/// report progress through a broadcast stream. Interrupted jobs are recovered on
/// startup and shown as failed instead of silently disappearing.
library;

import 'dart:async';
import 'dart:collection';

import 'package:uuid/uuid.dart';

import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/services/installation_coordinator.dart';

import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';

/// Enqueues and runs installation/download jobs.
class DownloadQueueService {
  DownloadQueueService({
    required this.coordinator,
    required this.repository,
    this.maxConcurrent = 2,
  });

  final InstallationCoordinator coordinator;
  final DownloadJobRepository repository;
  int maxConcurrent;

  final Queue<String> _pending = Queue<String>();
  final Map<String, _RunningJob> _running = <String, _RunningJob>{};
  final Map<String, _JobSpec> _specs = <String, _JobSpec>{};
  final Map<String, DownloadJob> _jobs = <String, DownloadJob>{};
  final StreamController<List<DownloadJob>> _updates =
      StreamController<List<DownloadJob>>.broadcast();
  final Uuid _uuid = const Uuid();
  bool _disposed = false;

  /// Stream of the full job list, newest first.
  Stream<List<DownloadJob>> get updates => _updates.stream;

  /// Loads persisted jobs and marks previously running jobs as interrupted.
  void restore() {
    repository.recoverInterruptedJobs();
    for (final job in repository.all()) {
      _jobs[job.id] = job;
    }
    _emit();
  }

  List<DownloadJob> get jobs {
    final list = _jobs.values.toList()
      ..sort((a, b) {
        final byCreated = b.createdAt.compareTo(a.createdAt);
        return byCreated != 0 ? byCreated : b.priority.compareTo(a.priority);
      });
    return list;
  }

  /// Number of active or queued jobs.
  int get activeCount =>
      _jobs.values.where((j) => !j.status.isTerminal).length;

  /// Enqueues an installation job and returns its id.
  String enqueueInstall({
    required String toolId,
    required String toolName,
    required String providerId,
    String? version,
    bool allowUnverifiedChecksum = false,
  }) {
    final job = DownloadJob(
      id: _uuid.v4(),
      title: 'Install $toolName${version == null ? '' : ' $version'}',
      kind: 'install',
      toolId: toolId,
      version: version,
      providerId: providerId,
      status: DownloadStatus.queued,
      message: 'Waiting in queue…',
    );
    _jobs[job.id] = job;
    _specs[job.id] = _JobSpec(job.id, allowUnverifiedChecksum);
    _pending.add(job.id);
    repository.upsert(job);
    _emit();
    _pump();
    return job.id;
  }

  /// Cancels a queued or running job.
  void cancel(String jobId) {
    final job = _jobs[jobId];
    if (job == null || job.status.isTerminal) return;
    final running = _running[jobId];
    if (running != null) {
      running.cancellation.cancel();
      return;
    }
    _pending.remove(jobId);
    job
      ..status = DownloadStatus.cancelled
      ..message = 'Cancelled before it started.'
      ..finishedAt = DateTime.now();
    repository.upsert(job);
    _emit();
  }

  /// Retries a failed or cancelled job.
  void retry(String jobId) {
    final job = _jobs[jobId];
    if (job == null || !job.status.isTerminal) return;
    if (job.status == DownloadStatus.completed) return;
    job
      ..status = DownloadStatus.queued
      ..progress = 0
      ..bytesReceived = 0
      ..errorMessage = null
      ..message = 'Retrying…'
      ..attempts = job.attempts + 1
      ..finishedAt = null
      ..startedAt = null;
    _pending.add(jobId);
    repository.upsert(job);
    _emit();
    _pump();
  }

  /// Removes a finished job from the list.
  void remove(String jobId) {
    final job = _jobs[jobId];
    if (job == null) return;
    if (!job.status.isTerminal) cancel(jobId);
    _jobs.remove(jobId);
    repository.delete(jobId);
    _emit();
  }

  /// Clears all finished jobs.
  void clearFinished() {
    _jobs.removeWhere((_, job) => job.status.isTerminal);
    repository.clearFinished();
    _emit();
  }

  void _pump() {
    if (_disposed) return;
    while (_running.length < maxConcurrent && _pending.isNotEmpty) {
      final jobId = _pending.removeFirst();
      final job = _jobs[jobId];
      if (job == null || job.status.isTerminal) continue;
      unawaited(_run(job));
    }
  }

  Future<void> _run(DownloadJob job) async {
    final token = _JobCancellation();
    _running[job.id] = _RunningJob(job.id, token);
    job
      ..status = DownloadStatus.downloading
      ..startedAt = DateTime.now()
      ..message = 'Starting…';
    repository.upsert(job);
    _emit();

    try {
      final outcome = await coordinator.install(
        InstallRequest(
          toolId: job.toolId ?? '',
          providerId: job.providerId ?? '',
          version: job.version,
          allowUnverifiedChecksum: _specs[job.id]?.allowUnverifiedChecksum ?? false,
        ),
        cancellation: token,
        onProgress: (progress) {
          job.progress = progress.fraction ?? job.progress;
          job.bytesReceived = progress.bytesReceived ?? job.bytesReceived;
          job.totalBytes = progress.totalBytes ?? job.totalBytes;
          job.bytesPerSecond = progress.bytesPerSecond ?? job.bytesPerSecond;
          job.message = progress.message ?? job.message;
          job.status = _mapPhase(progress.phase, job.status);
          repository.upsert(job);
          _emit();
        },
      );
      job.logPath = outcome.logPath;
      if (outcome.success) {
        job
          ..status = DownloadStatus.completed
          ..progress = 1
          ..message = outcome.verified ? 'Installed and verified.' : 'Installed.'
          ..finishedAt = DateTime.now();
      } else if (outcome.cancelled) {
        job
          ..status = DownloadStatus.cancelled
          ..message = 'Cancelled by the user.'
          ..finishedAt = DateTime.now();
      } else {
        job
          ..status = DownloadStatus.failed
          ..errorMessage = outcome.message
          ..message = outcome.message
          ..finishedAt = DateTime.now();
      }
    } on Object catch (error) {
      job
        ..status = DownloadStatus.failed
        ..errorMessage = '$error'
        ..message = 'The job failed: $error'
        ..finishedAt = DateTime.now();
    } finally {
      _running.remove(job.id);
      repository.upsert(job);
      _emit();
      _pump();
    }
  }

  DownloadStatus _mapPhase(String phase, DownloadStatus current) {
    switch (phase) {
      case 'downloading':
        return DownloadStatus.downloading;
      case 'verifying':
        return DownloadStatus.verifying;
      case 'extracting':
      case 'installing':
        return DownloadStatus.installing;
      case 'completed':
        return DownloadStatus.completed;
      default:
        return current;
    }
  }

  void _emit() {
    if (_updates.isClosed) return;
    _updates.add(jobs);
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final running in _running.values) {
      running.cancellation.cancel();
    }
    await _updates.close();
  }
}

/// Internal spec for a job's extra flags.
class _JobSpec {
  _JobSpec(this.id, this.allowUnverifiedChecksum);
  final String id;
  final bool allowUnverifiedChecksum;
}

class _RunningJob {
  _RunningJob(this.id, this.cancellation);
  final String id;
  final _JobCancellation cancellation;
}

class _JobCancellation extends CancellationToken {
  bool _cancelled = false;

  @override
  bool get isCancelled => _cancelled;

  @override
  void cancel() => _cancelled = true;

  @override
  void reset() => _cancelled = false;

  @override
  void throwIfCancelled() {
    if (_cancelled) {
      throw const OperationCancelledException();
    }
  }
}
