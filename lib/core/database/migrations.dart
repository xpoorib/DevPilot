/// Versioned SQLite schema migrations.
///
/// Each migration runs inside a transaction and is recorded in
/// `schema_migrations`. Migrations are append-only: never edit a migration that
/// has shipped, add a new one instead.
library;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';

/// A single forward migration.
class Migration {
  const Migration({required this.version, required this.statements, this.description = ''});

  /// Monotonically increasing schema version.
  final int version;

  /// SQL statements executed in order inside one transaction.
  final List<String> statements;

  final String description;
}

/// Ordered list of migrations for the DevPilot database.
const List<Migration> devPilotMigrations = <Migration>[
  Migration(
    version: 1,
    description: 'Baseline schema: installations, history, profiles, settings, logs.',
    statements: <String>[
      '''
      CREATE TABLE IF NOT EXISTS tools (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        website TEXT,
        documentation TEXT,
        manifest_version INTEGER NOT NULL DEFAULT 1,
        is_supported INTEGER NOT NULL DEFAULT 1,
        notes TEXT,
        updated_at TEXT NOT NULL
      )
      ''',
      '''
      CREATE TABLE IF NOT EXISTS installations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tool_id TEXT NOT NULL,
        version TEXT NOT NULL,
        install_path TEXT,
        executable_path TEXT,
        source TEXT NOT NULL DEFAULT 'detected',
        is_active INTEGER NOT NULL DEFAULT 0,
        managed_by_devpilot INTEGER NOT NULL DEFAULT 0,
        provider_id TEXT,
        verified_at TEXT,
        detected_at TEXT NOT NULL,
        architecture TEXT,
        extra_json TEXT,
        UNIQUE (tool_id, version, install_path, executable_path)
      )
      ''',
      'CREATE INDEX IF NOT EXISTS idx_installations_tool ON installations (tool_id)',
      'CREATE INDEX IF NOT EXISTS idx_installations_active ON installations (is_active)',
      '''
      CREATE TABLE IF NOT EXISTS installation_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tool_id TEXT NOT NULL,
        tool_name TEXT,
        kind TEXT NOT NULL,
        status TEXT NOT NULL,
        started_at TEXT NOT NULL,
        finished_at TEXT,
        summary TEXT,
        log_path TEXT,
        from_version TEXT,
        to_version TEXT,
        provider_id TEXT,
        error_message TEXT,
        metadata_json TEXT
      )
      ''',
      'CREATE INDEX IF NOT EXISTS idx_history_started ON installation_history (started_at DESC)',
      'CREATE INDEX IF NOT EXISTS idx_history_tool ON installation_history (tool_id)',
      '''
      CREATE TABLE IF NOT EXISTS project_profiles (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        description TEXT NOT NULL DEFAULT '',
        project_path TEXT,
        tools_json TEXT NOT NULL DEFAULT '[]',
        variables_json TEXT NOT NULL DEFAULT '[]',
        template_id TEXT,
        color_value INTEGER,
        is_active INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
      ''',
      '''
      CREATE TABLE IF NOT EXISTS environment_backups (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        scope TEXT NOT NULL,
        reason TEXT NOT NULL,
        variables_encrypted TEXT NOT NULL,
        tool_id TEXT,
        operation_id TEXT,
        created_at TEXT NOT NULL,
        restored_at TEXT
      )
      ''',
      'CREATE INDEX IF NOT EXISTS idx_backups_created ON environment_backups (created_at DESC)',
      '''
      CREATE TABLE IF NOT EXISTS activity_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        occurred_at TEXT NOT NULL,
        level TEXT NOT NULL,
        category TEXT NOT NULL,
        message TEXT NOT NULL,
        details TEXT,
        related_tool_id TEXT,
        operation_id TEXT
      )
      ''',
      'CREATE INDEX IF NOT EXISTS idx_logs_occurred ON activity_logs (occurred_at DESC)',
      'CREATE INDEX IF NOT EXISTS idx_logs_level ON activity_logs (level)',
      '''
      CREATE TABLE IF NOT EXISTS settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
      ''',
      '''
      CREATE TABLE IF NOT EXISTS download_jobs (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        kind TEXT NOT NULL,
        tool_id TEXT,
        version TEXT,
        provider_id TEXT,
        status TEXT NOT NULL,
        progress REAL NOT NULL DEFAULT 0,
        bytes_received INTEGER NOT NULL DEFAULT 0,
        total_bytes INTEGER,
        message TEXT,
        source_url TEXT,
        log_path TEXT,
        created_at TEXT NOT NULL,
        started_at TEXT,
        finished_at TEXT,
        error_message TEXT,
        priority INTEGER NOT NULL DEFAULT 100,
        attempts INTEGER NOT NULL DEFAULT 0
      )
      ''',
      'CREATE INDEX IF NOT EXISTS idx_jobs_status ON download_jobs (status)',
    ],
  ),
  Migration(
    version: 2,
    description: 'Tool version catalogue cache and per-project version pins.',
    statements: <String>[
      '''
      CREATE TABLE IF NOT EXISTS version_catalogue (
        tool_id TEXT NOT NULL,
        version TEXT NOT NULL,
        source TEXT NOT NULL,
        provider_id TEXT,
        released_at TEXT,
        is_available INTEGER NOT NULL DEFAULT 1,
        checked_at TEXT NOT NULL,
        PRIMARY KEY (tool_id, version, source)
      )
      ''',
      '''
      CREATE TABLE IF NOT EXISTS project_version_pins (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        project_path TEXT NOT NULL,
        tool_id TEXT NOT NULL,
        version TEXT NOT NULL,
        created_at TEXT NOT NULL,
        UNIQUE (project_path, tool_id)
      )
      ''',
    ],
  ),
  Migration(
    version: 3,
    description: 'Profile directory aliases and activity retention index.',
    statements: <String>[
      'ALTER TABLE project_profiles ADD COLUMN last_activated_at TEXT',
      'CREATE INDEX IF NOT EXISTS idx_history_status ON installation_history (status)',
    ],
  ),
];

/// Simple migration runner that is independent of the sqlite3 package.
class MigrationRunner {
  MigrationRunner({
    required this.currentVersion,
    required this.execute,
    required this.transaction,
    required this.migrations,
  });

  /// Callback returning the highest applied migration version.
  final int Function() currentVersion;

  /// Executes a SQL statement (DDL cannot be parameterised in SQLite).
  ///
  /// Binding values still matters for the statements that *do* carry data, so
  /// [parameters] is always forwarded. Callers pass `const []` when a statement
  /// takes no values.
  final void Function(String sql, List<Object?> parameters) execute;

  /// Runs [body] inside a transaction, rolling back if it throws.
  final void Function(void Function() body) transaction;

  final List<Migration> migrations;

  /// Applies all pending migrations in ascending version order.
  ///
  /// Returns the list of versions that were applied.
  ///
  /// Each migration is atomic: all of its statements, the `schema_migrations`
  /// row and the `user_version` bump commit together, or none of them do. A
  /// half-applied migration is the one failure mode this schema cannot recover
  /// from — the next launch would see `user_version` behind a schema that
  /// already has some of the columns, and every later migration would then fail
  /// on `duplicate column name` with no record of what had succeeded.
  List<int> run() {
    final applied = <int>[];
    final sorted = List<Migration>.from(migrations)
      ..sort((a, b) => a.version.compareTo(b.version));

    // Guard against duplicate or unsorted migration definitions.
    var previous = 0;
    for (final migration in sorted) {
      if (migration.version <= previous) {
        throw DatabaseException(
          'Migration versions must be unique and ascending.',
          details: 'duplicate or unsorted version ${migration.version}',
        );
      }
      previous = migration.version;
    }

    var version = currentVersion();
    for (final migration in sorted) {
      if (migration.version <= version) continue;
      transaction(() {
        for (final statement in migration.statements) {
          if (statement.trim().isEmpty) continue;
          execute(statement, const <Object?>[]);
        }
        // Parameterised rather than interpolated: the timestamp is the only
        // value here, and building it into the SQL is how a stray quote in a
        // future column would turn into a syntax error.
        execute(
          'INSERT INTO schema_migrations (version, applied_at) VALUES (?, ?)',
          <Object?>[migration.version, DateTime.now().toUtc().toIso8601String()],
        );
        execute('PRAGMA user_version = ${migration.version}', const <Object?>[]);
      });
      version = migration.version;
      applied.add(migration.version);
    }
    return applied;
  }

  /// The newest schema version known to the application.
  int get targetVersion => migrations.isEmpty
      ? 0
      : (migrations.map((m) => m.version).reduce((a, b) => a > b ? a : b));
}
