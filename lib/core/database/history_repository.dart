/// Persistence for installation history and activity logs.

import 'dart:convert';

import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/models/installation.dart';

/// CRUD operations for `installation_history`.
class HistoryRepository {
  HistoryRepository(this._db);

  final DevPilotDatabase _db;

  /// Creates a history row in `pending`/`running` state and returns its id.
  int start({
    required String toolId,
    String? toolName,
    required OperationKind kind,
    String? fromVersion,
    String? toVersion,
    String? providerId,
    String? summary,
    String? logPath,
  }) {
    _db.execute(
      '''
      INSERT INTO installation_history (
        tool_id, tool_name, kind, status, started_at, summary, log_path,
        from_version, to_version, provider_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      <Object?>[
        toolId,
        toolName,
        kind.id,
        OperationStatus.running.id,
        DateTime.now().toUtc().toIso8601String(),
        summary,
        logPath,
        fromVersion,
        toVersion,
        providerId,
      ],
    );
    final row = _db.selectOne('SELECT last_insert_rowid() AS id');
    return (row?['id'] as int?) ?? 0;
  }

  /// Marks a history row as finished.
  void finish(
    int id, {
    required OperationStatus status,
    String? summary,
    String? errorMessage,
    Map<String, Object?>? metadata,
    String? logPath,
  }) {
    _db.execute(
      '''
      UPDATE installation_history SET
        status = ?, finished_at = ?, summary = COALESCE(?, summary),
        error_message = ?, metadata_json = COALESCE(?, metadata_json),
        log_path = COALESCE(?, log_path)
      WHERE id = ?
      ''',
      <Object?>[
        status.id,
        DateTime.now().toUtc().toIso8601String(),
        summary,
        errorMessage,
        metadata == null ? null : jsonEncode(metadata),
        logPath,
        id,
      ],
    );
  }

  /// Recent history entries, newest first.
  List<InstallationHistoryEntry> recent({int limit = 50, String? toolId}) {
    final rows = toolId == null
        ? _db.select(
            'SELECT * FROM installation_history ORDER BY started_at DESC LIMIT ?',
            <Object?>[limit],
          )
        : _db.select(
            'SELECT * FROM installation_history WHERE tool_id = ? '
            'ORDER BY started_at DESC LIMIT ?',
            <Object?>[toolId, limit],
          );
    return rows.map(_fromRow).toList(growable: false);
  }

  InstallationHistoryEntry? byId(int id) {
    final row = _db.selectOne('SELECT * FROM installation_history WHERE id = ?', <Object?>[id]);
    return row == null ? null : _fromRow(row);
  }

  /// Deletes entries older than [retention]; returns the number removed.
  int pruneOlderThan(Duration retention) {
    final cutoff = DateTime.now().toUtc().subtract(retention).toIso8601String();
    final before = count();
    _db.execute('DELETE FROM installation_history WHERE started_at < ?', <Object?>[cutoff]);
    return before - count();
  }

  int count() {
    final row = _db.selectOne('SELECT COUNT(*) AS c FROM installation_history');
    return (row?['c'] as int?) ?? 0;
  }

  InstallationHistoryEntry _fromRow(dynamic row) {
    final metaRaw = row['metadata_json'] as String?;
    Map<String, Object?>? meta;
    if (metaRaw != null && metaRaw.isNotEmpty) {
      final decoded = jsonDecode(metaRaw);
      if (decoded is Map<String, dynamic>) meta = decoded;
    }
    return InstallationHistoryEntry(
      id: row['id'] as int?,
      toolId: row['tool_id'] as String,
      toolName: row['tool_name'] as String?,
      kind: OperationKind.fromId(row['kind'] as String?),
      status: OperationStatus.fromId(row['status'] as String?),
      startedAt: DateTime.tryParse(row['started_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      finishedAt: DateTime.tryParse(row['finished_at'] as String? ?? '')?.toLocal(),
      summary: row['summary'] as String?,
      logPath: row['log_path'] as String?,
      fromVersion: row['from_version'] as String?,
      toVersion: row['to_version'] as String?,
      providerId: row['provider_id'] as String?,
      errorMessage: row['error_message'] as String?,
      metadata: meta,
    );
  }
}

/// Persistence for the activity log with level filtering and retention.
class ActivityLogRepository {
  ActivityLogRepository(this._db);

  final DevPilotDatabase _db;

  void add(ActivityLogEntry entry, {int maxEntries = 5000}) {
    _db.execute(
      '''
      INSERT INTO activity_logs (
        occurred_at, level, category, message, details, related_tool_id, operation_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ''',
      <Object?>[
        entry.occurredAt.toUtc().toIso8601String(),
        entry.level.id,
        entry.category.id,
        entry.message,
        entry.details,
        entry.relatedToolId,
        entry.operationId,
      ],
    );
    _trim(maxEntries);
  }

  List<ActivityLogEntry> query({
    int limit = 200,
    LogLevel? minimumLevel,
    LogCategory? category,
    String? search,
  }) {
    final where = <String>[];
    final parameters = <Object?>[];
    if (minimumLevel != null) {
      final levels = LogLevel.values
          .where((l) => l.index >= minimumLevel.index)
          .map((l) => l.id)
          .toList();
      where.add('level IN (${List<String>.filled(levels.length, '?').join(',')})');
      parameters.addAll(levels);
    }
    if (category != null) {
      where.add('category = ?');
      parameters.add(category.id);
    }
    if (search != null && search.trim().isNotEmpty) {
      where.add('(message LIKE ? OR details LIKE ?)');
      final pattern = '%${search.trim()}%';
      parameters.addAll(<Object?>[pattern, pattern]);
    }
    final sql = StringBuffer('SELECT * FROM activity_logs');
    if (where.isNotEmpty) sql.write(' WHERE ${where.join(' AND ')}');
    sql.write(' ORDER BY occurred_at DESC LIMIT ?');
    parameters.add(limit);
    final rows = _db.select(sql.toString(), parameters);
    return rows.map(_fromRow).toList(growable: false);
  }

  int count({LogLevel? minimumLevel}) {
    if (minimumLevel == null) {
      final row = _db.selectOne('SELECT COUNT(*) AS c FROM activity_logs');
      return (row?['c'] as int?) ?? 0;
    }
    final levels = LogLevel.values
        .where((l) => l.index >= minimumLevel.index)
        .map((l) => l.id)
        .toList();
    final row = _db.selectOne(
      'SELECT COUNT(*) AS c FROM activity_logs '
      'WHERE level IN (${List<String>.filled(levels.length, '?').join(',')})',
      levels,
    );
    return (row?['c'] as int?) ?? 0;
  }

  void clear() => _db.execute('DELETE FROM activity_logs');

  void _trim(int maxEntries) {
    final total = count();
    if (total <= maxEntries) return;
    _db.execute(
      'DELETE FROM activity_logs WHERE id IN ('
      'SELECT id FROM activity_logs ORDER BY occurred_at ASC LIMIT ?)',
      <Object?>[total - maxEntries],
    );
  }

  ActivityLogEntry _fromRow(dynamic row) => ActivityLogEntry(
        id: row['id'] as int?,
        occurredAt: DateTime.tryParse(row['occurred_at'] as String? ?? '')?.toLocal() ??
            DateTime.now(),
        level: LogLevel.fromId(row['level'] as String?),
        category: LogCategory.fromId(row['category'] as String?),
        message: row['message'] as String? ?? '',
        details: row['details'] as String?,
        relatedToolId: row['related_tool_id'] as String?,
        operationId: row['operation_id'] as String?,
      );
}
