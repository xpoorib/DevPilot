/// Activity log and download-queue models.

import 'installation.dart';

/// Severity of an activity log entry.
enum LogLevel {
  debug('debug', 'Debug'),
  info('info', 'Info'),
  warning('warning', 'Warning'),
  error('error', 'Error');

  const LogLevel(this.id, this.label);

  final String id;
  final String label;

  static LogLevel fromId(String? id) {
    for (final value in LogLevel.values) {
      if (value.id == id) return value;
    }
    return LogLevel.info;
  }
}

/// Logical grouping used to filter the activity log.
enum LogCategory {
  application('application', 'Application'),
  detection('detection', 'Detection'),
  installation('installation', 'Installation'),
  process('process', 'Process'),
  environment('environment', 'Environment'),
  database('database', 'Database'),
  security('security', 'Security'),
  download('download', 'Download'),
  diagnostics('diagnostics', 'Diagnostics');

  const LogCategory(this.id, this.label);

  final String id;
  final String label;

  static LogCategory fromId(String? id) {
    for (final value in LogCategory.values) {
      if (value.id == id) return value;
    }
    return LogCategory.application;
  }
}

/// A persisted activity log entry.
class ActivityLogEntry {
  const ActivityLogEntry({
    this.id,
    required this.occurredAt,
    required this.level,
    required this.category,
    required this.message,
    this.details,
    this.relatedToolId,
    this.operationId,
  });

  final int? id;
  final DateTime occurredAt;
  final LogLevel level;
  final LogCategory category;
  final String message;

  /// Optional secret-free detail string.
  final String? details;

  final String? relatedToolId;
  final String? operationId;
}

/// A queued download/installation job.
class DownloadJob {
  DownloadJob({
    required this.id,
    required this.title,
    required this.kind,
    this.toolId,
    this.version,
    this.providerId,
    this.status = DownloadStatus.queued,
    this.progress = 0,
    this.bytesReceived = 0,
    this.totalBytes,
    this.bytesPerSecond = 0,
    this.message,
    this.sourceUrl,
    this.logPath,
    DateTime? createdAt,
    this.startedAt,
    this.finishedAt,
    this.errorMessage,
    this.priority = 100,
    this.attempts = 0,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  final String title;

  /// `install`, `update`, `download`.
  final String kind;
  final String? toolId;
  final String? version;
  final String? providerId;
  DownloadStatus status;

  /// 0.0 – 1.0.
  double progress;
  int bytesReceived;
  int? totalBytes;
  double bytesPerSecond;
  String? message;
  final String? sourceUrl;
  String? logPath;
  final DateTime createdAt;
  DateTime? startedAt;
  DateTime? finishedAt;
  String? errorMessage;
  final int priority;
  int attempts;

  Duration? get elapsed => startedAt == null
      ? null
      : (finishedAt ?? DateTime.now()).difference(startedAt!);

  /// Estimated remaining time, when measurable.
  Duration? get eta {
    if (status != DownloadStatus.downloading ||
        bytesPerSecond <= 0 ||
        totalBytes == null ||
        totalBytes! <= 0) {
      return null;
    }
    final remaining = totalBytes! - bytesReceived;
    if (remaining <= 0) return Duration.zero;
    return Duration(seconds: (remaining / bytesPerSecond).ceil());
  }
}

/// Lifecycle state of a download job.
enum DownloadStatus {
  queued('queued', 'Queued'),
  downloading('downloading', 'Downloading'),
  verifying('verifying', 'Verifying'),
  installing('installing', 'Installing'),
  completed('completed', 'Completed'),
  failed('failed', 'Failed'),
  cancelled('cancelled', 'Cancelled');

  const DownloadStatus(this.id, this.label);

  final String id;
  final String label;

  static DownloadStatus fromId(String? id) {
    for (final value in DownloadStatus.values) {
      if (value.id == id) return value;
    }
    return DownloadStatus.queued;
  }

  bool get isTerminal =>
      this == DownloadStatus.completed ||
      this == DownloadStatus.failed ||
      this == DownloadStatus.cancelled;

  bool get isActive => !isTerminal && this != DownloadStatus.queued;

  OperationKind get operationKind {
    switch (this) {
      case DownloadStatus.queued:
      case DownloadStatus.downloading:
      case DownloadStatus.verifying:
        return OperationKind.download;
      case DownloadStatus.installing:
      case DownloadStatus.completed:
      case DownloadStatus.failed:
      case DownloadStatus.cancelled:
        return OperationKind.install;
    }
  }
}
