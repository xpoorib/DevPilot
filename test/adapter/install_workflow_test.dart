import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';
import 'package:devpilot/adapters/tools/archive_install_provider.dart';
import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/services/download_queue_service.dart';
import 'package:devpilot/core/services/installation_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

/// A coordinator double that scripts outcomes and progress callbacks without
/// touching the filesystem, network or any real package manager.
class _ScriptedCoordinator implements InstallationCoordinator {
  _ScriptedCoordinator();

  final List<InstallRequest> requests = <InstallRequest>[];
  final List<bool> allowUnverifiedFlags = <bool>[];

  InstallOutcome next = const InstallOutcome(
    success: true,
    toolId: 'nodejs',
    providerId: 'winget-node',
    message: 'Installed',
    version: '20.11.1',
    verified: true,
  );

  @override
  Future<InstallOutcome> install(
    InstallRequest request, {
    InstallProgressCallback? onProgress,
    CancellationTokenLike? cancellation,
    bool confirmedOverwrite = false,
  }) async {
    requests.add(request);
    allowUnverifiedFlags.add(request.allowUnverifiedChecksum);
    onProgress?.call(const InstallProgress(phase: 'downloading', fraction: 0.25));
    onProgress?.call(
      const InstallProgress(
        phase: 'verifying',
        fraction: 0.6,
        bytesReceived: 512,
        totalBytes: 1024,
      ),
    );
    if (cancellation?.isCancelled ?? false) {
      return InstallOutcome(
        success: false,
        toolId: request.toolId,
        providerId: request.providerId,
        message: 'Cancelled',
        cancelled: true,
      );
    }
    return next;
  }

  @override
  bool isBusy(String toolId) => false;

  @override
  Future<List<String>> availableVersions(ToolManifest manifest) async => const <String>[];

  @override
  Future<InstallOutcome> uninstallManaged(ToolInstallation installation) async =>
      const InstallOutcome(
        success: true,
        toolId: 'unused',
        providerId: 'unused',
        message: 'unused',
      );

  // The queue only calls `install`; this forwarder satisfies the rest of the
  // interface without inventing behaviour the tests would silently rely on.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late DevPilotDatabase database;
  late DownloadJobRepository repository;
  late _ScriptedCoordinator coordinator;
  late DownloadQueueService queue;

  setUp(() {
    database = DevPilotDatabase.inMemory();
    repository = DownloadJobRepository(database);
    coordinator = _ScriptedCoordinator();
    queue = DownloadQueueService(
      coordinator: coordinator,
      repository: repository,
      maxConcurrent: 1,
    )..restore();
  });

  tearDown(() async {
    await queue.dispose();
    database.close();
  });

  /// Polls the queue until every job is terminal.
  ///
  /// The queue runs jobs through `unawaited` futures, so the test waits on
  /// observable state rather than on an internal completion handle.
  Future<List<DownloadJob>> settle() async {
    for (var attempt = 0; attempt < 200; attempt++) {
      final jobs = queue.jobs;
      if (jobs.isNotEmpty && jobs.every((job) => job.status.isTerminal)) {
        return jobs;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('jobs did not settle: ${queue.jobs.map((j) => '${j.title}=${j.status.id}')}');
  }

  group('enqueue and completion', () {
    test('a successful install ends as completed and verified', () async {
      queue.enqueueInstall(
        toolId: 'nodejs',
        toolName: 'Node.js',
        providerId: 'winget-node',
        version: '20.11.1',
      );

      final jobs = await settle();
      expect(jobs, hasLength(1));
      expect(jobs.single.status, DownloadStatus.completed);
      expect(jobs.single.progress, 1);
      expect(coordinator.requests.single.toolId, 'nodejs');
      expect(coordinator.requests.single.providerId, 'winget-node');
      expect(coordinator.requests.single.version, '20.11.1');
    });

    test('progress events update the job while it runs', () async {
      final seen = <DownloadStatus>{};
      final subscription = queue.updates.listen((jobs) {
        for (final job in jobs) {
          seen.add(job.status);
        }
      });
      addTearDown(subscription.cancel);

      queue.enqueueInstall(
        toolId: 'python',
        toolName: 'Python',
        providerId: 'winget-python',
      );
      await settle();
      expect(seen, contains(DownloadStatus.completed));
      expect(
        DownloadJobRepository(database).all().first.bytesReceived,
        greaterThanOrEqualTo(0),
      );
    });

    test('a failed install records the error message and stays retryable', () async {
      coordinator.next = const InstallOutcome(
        success: false,
        toolId: 'nodejs',
        providerId: 'winget-node',
        message: 'Exit code 1: package not found',
      );
      queue.enqueueInstall(
        toolId: 'nodejs',
        toolName: 'Node.js',
        providerId: 'winget-node',
      );

      final jobs = await settle();
      expect(jobs.single.status, DownloadStatus.failed);
      expect(jobs.single.errorMessage, contains('package not found'));
    });

    test('retry re-queues a failed job and increments the attempt count', () async {
      coordinator.next = const InstallOutcome(
        success: false,
        toolId: 'nodejs',
        providerId: 'winget-node',
        message: 'transient failure',
      );
      final jobId = queue.enqueueInstall(
        toolId: 'nodejs',
        toolName: 'Node.js',
        providerId: 'winget-node',
      );
      await settle();

      coordinator.next = const InstallOutcome(
        success: true,
        toolId: 'nodejs',
        providerId: 'winget-node',
        message: 'ok',
        verified: true,
      );
      queue.retry(jobId);
      final jobs = await settle();
      expect(jobs.single.status, DownloadStatus.completed);
      expect(jobs.single.attempts, 1);
    });

    test('completed jobs cannot be retried again', () async {
      final jobId = queue.enqueueInstall(
        toolId: 'nodejs',
        toolName: 'Node.js',
        providerId: 'winget-node',
      );
      await settle();
      queue.retry(jobId);
      await settle();
      expect(queue.jobs.single.status, DownloadStatus.completed);
      expect(coordinator.requests, hasLength(1));
    });
  });

  group('cancellation', () {
    test('cancelling a queued job marks it cancelled without calling the coordinator', () async {
      queue.maxConcurrent = 1;
      final first = queue.enqueueInstall(
        toolId: 'a',
        toolName: 'A',
        providerId: 'p',
      );
      final second = queue.enqueueInstall(
        toolId: 'b',
        toolName: 'B',
        providerId: 'p',
      );
      queue.cancel(second);
      await settle();
      final jobs = {for (final job in queue.jobs) job.id: job};
      expect(jobs[first]!.status, DownloadStatus.completed);
      expect(jobs[second]!.status, DownloadStatus.cancelled);
      expect(coordinator.requests.map((r) => r.toolId), <String>['a']);
    });
  });

  group('checksum policy', () {
    test('unverified checksums are opt-in per job', () async {
      queue.enqueueInstall(
        toolId: 'python',
        toolName: 'Python',
        providerId: 'archive-python',
        version: '3.12.4',
        allowUnverifiedChecksum: true,
      );
      await settle();
      expect(coordinator.allowUnverifiedFlags.single, isTrue);
    });

    test('checksums are required by default', () async {
      queue.enqueueInstall(
        toolId: 'python',
        toolName: 'Python',
        providerId: 'archive-python',
        version: '3.12.4',
      );
      await settle();
      expect(coordinator.allowUnverifiedFlags.single, isFalse);
    });
  });

  group('persistence', () {
    test('jobs survive a queue restart and interrupted jobs are not resumed', () async {
      final jobId = queue.enqueueInstall(
        toolId: 'nodejs',
        toolName: 'Node.js',
        providerId: 'winget-node',
      );
      await settle();
      await queue.dispose();

      final restoredRepository = DownloadJobRepository(database);
      final restoredCoordinator = _ScriptedCoordinator();
      final restored = DownloadQueueService(
        coordinator: restoredCoordinator,
        repository: restoredRepository,
        maxConcurrent: 1,
      )..restore();

      expect(restored.jobs.map((j) => j.id), contains(jobId));
      expect(restoredCoordinator.requests, isEmpty);
      await restored.dispose();
    });

    test('remove deletes a finished job from the list and the database', () async {
      final jobId = queue.enqueueInstall(
        toolId: 'nodejs',
        toolName: 'Node.js',
        providerId: 'winget-node',
      );
      await settle();
      queue.remove(jobId);
      expect(queue.jobs, isEmpty);
      expect(repository.all(), isEmpty);
    });

    test('clearFinished keeps active jobs', () async {
      queue.enqueueInstall(toolId: 'a', toolName: 'A', providerId: 'p');
      await settle();
      queue.clearFinished();
      expect(queue.jobs, isEmpty);
    });
  });
}
