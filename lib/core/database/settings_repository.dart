/// Key/value settings and backup metadata persistence.

import 'dart:convert';

import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/models/environment_backup.dart';

/// Typed settings keys with defaults.
enum SettingKey {
  themeMode('theme.mode', 'dark'),
  accentColor('theme.accent', 'violet'),
  density('ui.density', 'comfortable'),
  reduceMotion('ui.reduce_motion', 'false'),
  managedRoot('storage.managedRoot', ''),
  autoDetectOnStartup('startup.autoDetect', 'true'),
  confirmDestructive('safety.confirmDestructive', 'true'),
  requireChecksums('safety.requireChecksums', 'true'),
  logRetentionDays('logging.retentionDays', '90'),
  historyRetentionDays('logging.historyRetentionDays', '365'),
  telemetryEnabled('privacy.telemetry', 'false'),
  lastDetectionAt('detection.lastRun', ''),
  onboardingComplete('ui.onboardingComplete', 'false'),
  downloadConcurrency('downloads.concurrency', '2'),
  defaultProvider('install.defaultProvider', 'winget'),
  schemaVersion('meta.schemaVersion', '1');

  const SettingKey(this.key, this.defaultValue);

  final String key;
  final String defaultValue;
}

/// Key/value settings repository.
class SettingsRepository {
  SettingsRepository(this._db);

  final DevPilotDatabase _db;

  String getString(SettingKey key) {
    final row = _db.selectOne('SELECT value FROM settings WHERE key = ?', <Object?>[key.key]);
    return (row?['value'] as String?) ?? key.defaultValue;
  }

  bool getBool(SettingKey key) => getString(key).toLowerCase() == 'true';

  int getInt(SettingKey key) => int.tryParse(getString(key)) ?? int.tryParse(key.defaultValue) ?? 0;

  DateTime? getDate(SettingKey key) {
    final raw = getString(key);
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  void setString(SettingKey key, String value) {
    _db.execute(
      'INSERT INTO settings (key, value, updated_at) VALUES (?, ?, ?) '
      'ON CONFLICT (key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at',
      <Object?>[key.key, value, DateTime.now().toUtc().toIso8601String()],
    );
  }

  void setBool(SettingKey key, bool value) => setString(key, value.toString());

  void setInt(SettingKey key, int value) => setString(key, value.toString());

  void setDate(SettingKey key, DateTime value) =>
      setString(key, value.toUtc().toIso8601String());

  /// All settings as a display-friendly map.
  Map<String, String> snapshot() {
    final rows = _db.select('SELECT key, value FROM settings ORDER BY key');
    return <String, String>{
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  /// Removes a setting so its default applies again.
  void reset(SettingKey key) {
    _db.execute('DELETE FROM settings WHERE key = ?', <Object?>[key.key]);
  }
}

/// Stores environment backups; values are encrypted by the caller.
class EnvironmentBackupRepository {
  EnvironmentBackupRepository(this._db);

  final DevPilotDatabase _db;

  /// Persists an encrypted backup payload.
  int insert({
    required EnvironmentScope scope,
    required String reason,
    required String encryptedPayload,
    String? toolId,
    String? operationId,
  }) {
    _db.execute(
      '''
      INSERT INTO environment_backups (scope, reason, variables_encrypted, tool_id, operation_id, created_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ''',
      <Object?>[
        scope.id,
        reason,
        encryptedPayload,
        toolId,
        operationId,
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    final row = _db.selectOne('SELECT last_insert_rowid() AS id');
    return (row?['id'] as int?) ?? 0;
  }

  /// Backup metadata (without decrypting the payload).
  List<EnvironmentBackup> recent({int limit = 40}) {
    final rows = _db.select(
      'SELECT id, scope, reason, tool_id, operation_id, created_at, restored_at '
      'FROM environment_backups ORDER BY created_at DESC LIMIT ?',
      <Object?>[limit],
    );
    return rows
        .map(
          (row) => EnvironmentBackup(
            id: row['id'] as int?,
            scope: EnvironmentScope.fromId(row['scope'] as String?),
            reason: row['reason'] as String,
            variables: const <String, String?>{},
            toolId: row['tool_id'] as String?,
            operationId: row['operation_id'] as String?,
            createdAt:
                DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ??
                    DateTime.now(),
            restoredAt: DateTime.tryParse(row['restored_at'] as String? ?? '')?.toLocal(),
          ),
        )
        .toList(growable: false);
  }

  /// Encrypted payload for a backup id.
  String? encryptedPayload(int id) {
    final row = _db.selectOne(
      'SELECT variables_encrypted FROM environment_backups WHERE id = ?',
      <Object?>[id],
    );
    return row?['variables_encrypted'] as String?;
  }

  void markRestored(int id) {
    _db.execute(
      'UPDATE environment_backups SET restored_at = ? WHERE id = ?',
      <Object?>[DateTime.now().toUtc().toIso8601String(), id],
    );
  }

  void delete(int id) {
    _db.execute('DELETE FROM environment_backups WHERE id = ?', <Object?>[id]);
  }

  /// Deletes backups older than [retention] days.
  int pruneOlderThan({int days = 120}) {
    final cutoff = DateTime.now().toUtc().subtract(Duration(days: days)).toIso8601String();
    _db.execute('DELETE FROM environment_backups WHERE created_at < ?', <Object?>[cutoff]);
    return _db.raw.updatedRows;
  }
}

/// Persistence for the download queue.
class DownloadJobRepository {
  DownloadJobRepository(this._db);

  final DevPilotDatabase _db;

  void upsert(DownloadJob job) {
    _db.execute(
      '''
      INSERT INTO download_jobs (
        id, title, kind, tool_id, version, provider_id, status, progress,
        bytes_received, total_bytes, message, source_url, log_path, created_at,
        started_at, finished_at, error_message, priority, attempts
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (id) DO UPDATE SET
        status = excluded.status,
        progress = excluded.progress,
        bytes_received = excluded.bytes_received,
        total_bytes = excluded.total_bytes,
        message = excluded.message,
        log_path = excluded.log_path,
        started_at = excluded.started_at,
        finished_at = excluded.finished_at,
        error_message = excluded.error_message,
        attempts = excluded.attempts
      ''',
      <Object?>[
        job.id,
        job.title,
        job.kind,
        job.toolId,
        job.version,
        job.providerId,
        job.status.id,
        job.progress,
        job.bytesReceived,
        job.totalBytes,
        job.message,
        job.sourceUrl,
        job.logPath,
        job.createdAt.toUtc().toIso8601String(),
        job.startedAt?.toUtc().toIso8601String(),
        job.finishedAt?.toUtc().toIso8601String(),
        job.errorMessage,
        job.priority,
        job.attempts,
      ],
    );
  }

  List<DownloadJob> all({int limit = 100}) {
    final rows = _db.select(
      'SELECT * FROM download_jobs ORDER BY created_at DESC LIMIT ?',
      <Object?>[limit],
    );
    return rows.map(_fromRow).toList(growable: false);
  }

  /// Resets jobs left running by a crash so they show as failed on restart.
  int recoverInterruptedJobs() {
    final rows = _db.select(
      "SELECT id FROM download_jobs WHERE status IN ('downloading', 'verifying', 'installing')",
    );
    for (final row in rows) {
      _db.execute(
        "UPDATE download_jobs SET status = 'failed', "
        "error_message = 'Interrupted when DevPilot exited.', "
        "finished_at = ? WHERE id = ?",
        <Object?>[DateTime.now().toUtc().toIso8601String(), row['id']],
      );
    }
    return rows.length;
  }

  void delete(String id) {
    _db.execute('DELETE FROM download_jobs WHERE id = ?', <Object?>[id]);
  }

  void clearFinished() {
    _db.execute(
      "DELETE FROM download_jobs WHERE status IN ('completed', 'failed', 'cancelled')",
    );
  }

  DownloadJob _fromRow(dynamic row) => DownloadJob(
        id: row['id'] as String,
        title: row['title'] as String,
        kind: row['kind'] as String,
        toolId: row['tool_id'] as String?,
        version: row['version'] as String?,
        providerId: row['provider_id'] as String?,
        status: DownloadStatus.fromId(row['status'] as String?),
        progress: (row['progress'] as num? ?? 0).toDouble(),
        bytesReceived: row['bytes_received'] as int? ?? 0,
        totalBytes: row['total_bytes'] as int?,
        message: row['message'] as String?,
        sourceUrl: row['source_url'] as String?,
        logPath: row['log_path'] as String?,
        createdAt:
            DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        startedAt: DateTime.tryParse(row['started_at'] as String? ?? '')?.toLocal(),
        finishedAt: DateTime.tryParse(row['finished_at'] as String? ?? '')?.toLocal(),
        errorMessage: row['error_message'] as String?,
        priority: row['priority'] as int? ?? 100,
        attempts: row['attempts'] as int? ?? 0,
      );
}

/// Version catalogue cache (available versions per tool/provider).
class VersionCatalogueRepository {
  VersionCatalogueRepository(this._db);

  final DevPilotDatabase _db;

  void replaceForTool(
    String toolId,
    String source,
    List<String> versions, {
    String? providerId,
    DateTime? releasedAt,
  }) {
    _db.transaction(() {
      _db.execute(
        'DELETE FROM version_catalogue WHERE tool_id = ? AND source = ?',
        <Object?>[toolId, source],
      );
      final checkedAt = DateTime.now().toUtc().toIso8601String();
      for (final version in versions) {
        _db.execute(
          'INSERT OR REPLACE INTO version_catalogue '
          '(tool_id, version, source, provider_id, released_at, is_available, checked_at) '
          'VALUES (?, ?, ?, ?, ?, 1, ?)',
          <Object?>[
            toolId,
            version,
            source,
            providerId,
            releasedAt?.toUtc().toIso8601String(),
            checkedAt,
          ],
        );
      }
    });
  }

  List<String> versionsFor(String toolId, {String? source}) {
    final rows = source == null
        ? _db.select(
            'SELECT version FROM version_catalogue WHERE tool_id = ? AND is_available = 1',
            <Object?>[toolId],
          )
        : _db.select(
            'SELECT version FROM version_catalogue '
            'WHERE tool_id = ? AND source = ? AND is_available = 1',
            <Object?>[toolId, source],
          );
    return rows.map((r) => r['version'] as String).toList(growable: false);
  }

  DateTime? lastChecked(String toolId) {
    final row = _db.selectOne(
      'SELECT MAX(checked_at) AS checked FROM version_catalogue WHERE tool_id = ?',
      <Object?>[toolId],
    );
    return DateTime.tryParse(row?['checked'] as String? ?? '')?.toLocal();
  }

  void clearForTool(String toolId) {
    _db.execute('DELETE FROM version_catalogue WHERE tool_id = ?', <Object?>[toolId]);
  }

  /// JSON-encodes a catalogue snapshot for export.
  String exportJson(String toolId) => jsonEncode(versionsFor(toolId));
}
