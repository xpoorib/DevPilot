/// SQLite connection bootstrap.
///
/// DevPilot uses `package:sqlite3` over FFI. On Windows the native library is
/// bundled by `sqlite3_flutter_libs`; on Linux (used for development and CI) the
/// system `libsqlite3.so` is used. Opening is centralised here so tests can
/// substitute an in-memory database.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3/open.dart';

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/database/migrations.dart';

/// Wraps a [Database] with DevPilot-specific pragmas and migration handling.
class DevPilotDatabase {
  /// Sentinel path that opens a private in-memory database (used by tests).
  static const String inMemoryDatabasePath = ':memory:';

  DevPilotDatabase._(this._database, this.path, this.errorHandler);

  final Database _database;
  final String path;
  final void Function(String message, Object error)? errorHandler;

  /// Opens (or creates) the database at [path].
  ///
  /// Pass `:memory:` for tests. Set [runMigrations] to `false` when the caller
  /// wants to inspect the raw schema.
  factory DevPilotDatabase.open({
    required String path,
    bool runMigrations = true,
    void Function(String message, Object error)? errorHandler,
  }) {
    _configureLibraryLoading();
    final Database raw;
    try {
      raw = sqlite3.open(path);
    } on SqliteException catch (error) {
      throw DatabaseException(
        'Unable to open the DevPilot database.',
        details: error.message,
        cause: error,
      );
    }

    final db = DevPilotDatabase._(raw, path, errorHandler);
    db._applyPragmas();
    if (runMigrations) {
      db.migrate();
    }
    return db;
  }

  /// Provides an in-memory database for tests.
  factory DevPilotDatabase.inMemory({bool runMigrations = true}) =>
      DevPilotDatabase.open(path: inMemoryDatabasePath, runMigrations: runMigrations);

  Database get raw => _database;
  bool get isOpen => _database.userVersion >= 0;
  int get userVersion => _database.userVersion;

  void _applyPragmas() {
    // WAL keeps reads responsive while background detection writes rows.
    _database.execute('PRAGMA journal_mode = WAL');
    _database.execute('PRAGMA synchronous = NORMAL');
    _database.execute('PRAGMA foreign_keys = ON');
    _database.execute('PRAGMA busy_timeout = 5000');
  }

  /// Runs pending migrations. Returns the applied versions.
  List<int> migrate() {
    _database.execute(
      'CREATE TABLE IF NOT EXISTS schema_migrations ('
      'version INTEGER PRIMARY KEY,'
      'applied_at TEXT NOT NULL'
      ')',
    );
    final runner = MigrationRunner(
      currentVersion: () => _database.userVersion,
      execute: (sql, parameters) {
        try {
          _database.execute(sql, parameters);
        } on SqliteException catch (error) {
          throw DatabaseException(
            'Migration statement failed.',
            details: error.message,
            cause: error,
          );
        }
      },
      // Delegates to the outer transaction helper so `BEGIN IMMEDIATE` and the
      // rollback path stay in one place.
      transaction: transaction,
      migrations: devPilotMigrations,
    );
    return runner.run();
  }

  /// Begins a transaction, rolling back if [body] throws.
  T transaction<T>(T Function() body) {
    _database.execute('BEGIN IMMEDIATE');
    try {
      final result = body();
      _database.execute('COMMIT');
      return result;
    } on Object {
      try {
        _database.execute('ROLLBACK');
      } on SqliteException catch (rollbackError) {
        errorHandler?.call('Rollback failed', rollbackError);
      }
      rethrow;
    }
  }

  /// Executes a statement without a result set.
  void execute(String sql, [List<Object?> parameters = const <Object?>[]]) {
    try {
      _database.execute(sql, parameters);
    } on SqliteException catch (error) {
      throw DatabaseException('Query failed.', details: error.message, cause: error);
    }
  }

  /// Executes a query and returns all rows.
  ResultSet select(String sql, [List<Object?> parameters = const <Object?>[]]) {
    try {
      return _database.select(sql, parameters);
    } on SqliteException catch (error) {
      throw DatabaseException('Query failed.', details: error.message, cause: error);
    }
  }

  /// Executes a query returning the first row, or `null`.
  Row? selectOne(String sql, [List<Object?> parameters = const <Object?>[]]) {
    final rows = select(sql, parameters);
    return rows.isEmpty ? null : rows.first;
  }

  /// `true` when [table] exists in the schema.
  bool tableExists(String table) {
    final row = selectOne(
      "SELECT name FROM sqlite_master WHERE type='table' AND name = ?",
      <Object?>[table],
    );
    return row != null;
  }

  /// Size of the database file(s) on disk, in bytes.
  int fileSizeBytes() {
    if (path == inMemoryDatabasePath) return 0;
    var total = 0;
    for (final suffix in <String>['', '-wal', '-shm']) {
      final file = File('$path$suffix');
      if (file.existsSync()) total += file.lengthSync();
    }
    return total;
  }

  /// Creates a consistent backup copy at [destination].
  void backupTo(String destination) {
    if (path == inMemoryDatabasePath) {
      throw const DatabaseException('In-memory databases cannot be backed up to disk.');
    }
    final destinationFile = File(destination);
    if (destinationFile.existsSync()) {
      destinationFile.deleteSync();
    }
    _database.execute("VACUUM INTO '${destination.replaceAll("'", "''")}'");
  }

  void close() {
    try {
      _database.dispose();
    } on SqliteException catch (error) {
      errorHandler?.call('Failed to close database', error);
    }
  }
}

/// Tracks whether the dynamic library override was configured.
bool _libraryConfigured = false;

void _configureLibraryLoading() {
  if (_libraryConfigured) return;
  _libraryConfigured = true;
  if (Platform.isWindows) {
    // sqlite3_flutter_libs exposes `sqlite3.dll` beside the executable.
    open.overrideFor(OperatingSystem.windows, () => DynamicLibrary.open('sqlite3.dll'));
  } else if (Platform.isLinux) {
    open.overrideFor(OperatingSystem.linux, () {
      for (final candidate in <String>[
        'libsqlite3.so',
        'libsqlite3.so.0',
        '/usr/lib/x86_64-linux-gnu/libsqlite3.so.0',
      ]) {
        try {
          return DynamicLibrary.open(candidate);
        } on Object {
          continue;
        }
      }
      throw const DatabaseException(
        'libsqlite3 was not found. Install sqlite3 (e.g. apt install libsqlite3-0).',
      );
    });
  } else if (Platform.isMacOS) {
    open.overrideFor(
      OperatingSystem.macOS,
      () => DynamicLibrary.open('libsqlite3.dylib'),
    );
  }
}
