import 'dart:io';

import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/database/history_repository.dart';
import 'package:devpilot/core/database/installation_repository.dart';
import 'package:devpilot/core/database/migrations.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

ToolInstallation _installation({
  String toolId = 'nodejs',
  String version = '20.11.1',
  bool isActive = false,
  InstallationSource source = InstallationSource.detected,
}) {
  return ToolInstallation(
    id: null,
    toolId: toolId,
    version: version,
    installPath: 'C:\\tools\\$toolId\\$version',
    executablePath: 'C:\\tools\\$toolId\\$version\\node.exe',
    source: source,
    isActive: isActive,
    managedByDevPilot: source == InstallationSource.managed,
    detectedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
  );
}

void main() {
  late DevPilotDatabase db;

  setUp(() {
    db = DevPilotDatabase.inMemory();
  });

  tearDown(() {
    db.close();
  });

  group('migrations', () {
    test('bring the schema to the current version with all tables', () {
      expect(db.userVersion, greaterThanOrEqualTo(3));
      final tables = db
          .select("SELECT name FROM sqlite_master WHERE type = 'table'")
          .map((row) => row['name'] as String)
          .toSet();
      expect(
        tables,
        containsAll(<String>[
          'installations',
          'tools',
          'installation_history',
          'activity_logs',
          'project_profiles',
          'project_version_pins',
          'settings',
          'environment_backups',
          'download_jobs',
          'version_catalogue',
        ]),
      );
    });

    test('re-opening a database file does not re-apply migrations', () {
      final directory = Directory.systemTemp.createTempSync('devpilot_db_test');
      addTearDown(() => directory.deleteSync(recursive: true));
      final path = p.join(directory.path, 'test.db');

      final first = DevPilotDatabase.open(path: path);
      final version = first.userVersion;
      first.close();

      final second = DevPilotDatabase.open(path: path);
      expect(second.userVersion, version);
      second.close();
    });
  });

  group('InstallationRepository', () {
    test('upserts and reads back installations', () {
      final repo = InstallationRepository(db);
      final saved = repo.upsert(_installation());
      expect(saved.id, isNotNull);
      expect(repo.byTool('nodejs').single.version, '20.11.1');
      expect(repo.all(), hasLength(1));
    });

    test('re-inserting the same identity updates instead of duplicating', () {
      final repo = InstallationRepository(db);
      repo.upsert(_installation());
      repo.upsert(_installation());
      expect(repo.byTool('nodejs'), hasLength(1));
    });

    test('keeps multiple versions of one tool distinct', () {
      final repo = InstallationRepository(db);
      repo.upsert(_installation(version: '20.11.1'));
      repo.upsert(_installation(version: '18.19.0'));
      expect(repo.byTool('nodejs'), hasLength(2));
    });

    test('setActive marks exactly one installation active per tool', () {
      final repo = InstallationRepository(db);
      final first = repo.upsert(_installation(version: '18.19.0'));
      final second = repo.upsert(_installation(version: '20.11.1'));

      repo.setActive('nodejs', first.id!, currentPathValue: first.installPath!);
      expect(repo.activeFor('nodejs')!.version, '18.19.0');

      repo.setActive('nodejs', second.id!, currentPathValue: second.installPath!);
      expect(repo.activeFor('nodejs')!.version, '20.11.1');
      expect(repo.byTool('nodejs').where((i) => i.isActive), hasLength(1));
    });

    test('clearActive removes the active flag', () {
      final repo = InstallationRepository(db);
      final saved = repo.upsert(_installation());
      repo.setActive('nodejs', saved.id!, currentPathValue: saved.installPath!);
      repo.clearActive('nodejs');
      expect(repo.activeFor('nodejs'), isNull);
    });

    test('managedOnly filters to DevPilot-managed installations', () {
      final repo = InstallationRepository(db);
      repo.upsert(_installation(version: '20.11.1'));
      repo.upsert(_installation(version: '18.19.0', source: InstallationSource.managed));
      expect(repo.managedOnly(), hasLength(1));
      expect(repo.managedOnly().single.version, '18.19.0');
    });

    test('delete removes only the requested row', () {
      final repo = InstallationRepository(db);
      final first = repo.upsert(_installation(version: '18.19.0'));
      repo.upsert(_installation(version: '20.11.1'));
      repo.delete(first.id!);
      expect(repo.byTool('nodejs').single.version, '20.11.1');
    });
  });

  group('SettingsRepository', () {
    test('returns documented defaults when unset', () {
      final settings = SettingsRepository(db);
      expect(settings.getString(SettingKey.themeMode), 'dark');
      expect(settings.getBool(SettingKey.confirmDestructive), isTrue);
      expect(settings.getInt(SettingKey.downloadConcurrency), 2);
    });

    test('persists typed values and survives a reset', () {
      final settings = SettingsRepository(db);
      settings.setString(SettingKey.themeMode, 'light');
      settings.setInt(SettingKey.downloadConcurrency, 4);
      settings.setBool(SettingKey.autoDetectOnStartup, false);

      expect(settings.getString(SettingKey.themeMode), 'light');
      expect(settings.getInt(SettingKey.downloadConcurrency), 4);
      expect(settings.getBool(SettingKey.autoDetectOnStartup), isFalse);

      settings.reset(SettingKey.themeMode);
      expect(settings.getString(SettingKey.themeMode), 'dark');
    });

    test('snapshot exposes every persisted key', () {
      final settings = SettingsRepository(db);
      settings.setString(SettingKey.defaultProvider, 'choco');
      expect(settings.snapshot()['install.defaultProvider'], 'choco');
    });
  });

  group('HistoryRepository', () {
    test('start and finish record a completed operation', () {
      final history = HistoryRepository(db);
      final id = history.start(
        toolId: 'nodejs',
        toolName: 'Node.js',
        kind: OperationKind.install,
        summary: 'Install Node.js 20.11.1',
      );
      history.finish(
        id,
        status: OperationStatus.succeeded,
        summary: 'Installed Node.js 20.11.1',
      );

      final entry = history.recent(limit: 10).first;
      expect(entry.id, id);
      expect(entry.toolId, 'nodejs');
      expect(entry.kind, OperationKind.install);
      expect(entry.status, OperationStatus.succeeded);
      expect(entry.finishedAt, isNotNull);
    });
  });

  group('migration runner', () {
    /// Migration list runner over a stand-in connection.
    ///
    /// The fake `transaction` restores the recorded version on a throw, which is
    /// what ROLLBACK does to `user_version` and the schema together; the point of
    /// these tests is the boundary, not SQLite itself.
    void runMigrations(
      List<Migration> migrations, {
      required void Function(int version) onVersion,
      int startVersion = 0,
    }) {
      var version = startVersion;
      MigrationRunner(
        currentVersion: () => version,
        execute: (sql, parameters) {
          if (sql.contains('FAIL_ME')) {
            throw const DatabaseException('statement failed');
          }
          if (sql.startsWith('PRAGMA user_version = ')) {
            version = int.parse(sql.split('=').last.trim());
          }
        },
        transaction: (body) {
          final before = version;
          try {
            body();
          } on Object {
            version = before;
            rethrow;
          }
        },
        migrations: migrations,
      ).run();
      onVersion(version);
    }

    test('a failing statement rolls the whole migration back', () {
      var version = 0;
      expect(
        () => runMigrations(
          const <Migration>[
            Migration(version: 1, statements: <String>['CREATE TABLE a (id TEXT)', 'FAIL_ME']),
          ],
          onVersion: (v) => version = v,
        ),
        throwsA(isA<DatabaseException>()),
      );
      // The version must not advance, or the next launch would treat a schema
      // that was never created as already migrated.
      expect(version, 0);
    });

    test('an applied migration advances user_version', () {
      var version = 0;
      runMigrations(
        const <Migration>[
          Migration(version: 1, statements: <String>['CREATE TABLE a (id TEXT)']),
        ],
        onVersion: (v) => version = v,
      );
      expect(version, 1);
    });

    test('rejects duplicate or unsorted migration versions', () {
      expect(
        () => runMigrations(
          const <Migration>[
            Migration(version: 2, statements: <String>['A']),
            Migration(version: 2, statements: <String>['B']),
          ],
          onVersion: (_) {},
        ),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('skips migrations at or below the current version', () {
      var version = 2;
      runMigrations(
        const <Migration>[
          Migration(version: 1, statements: <String>['OLD']),
          Migration(version: 2, statements: <String>['ALSO_OLD']),
          Migration(version: 3, statements: <String>['NEW']),
        ],
        onVersion: (v) => version = v,
        startVersion: 2,
      );
      expect(version, 3);
    });
  });

  group('transactions', () {
    test('roll back all statements when one throws', () {
      final repo = InstallationRepository(db);
      expect(
        () => db.transaction(() {
          repo.upsert(_installation(version: '1.0.0'));
          throw StateError('boom');
        }),
        throwsA(isA<StateError>()),
      );
      expect(repo.byTool('nodejs'), isEmpty);
    });

    test('commit multiple writes together', () {
      final repo = InstallationRepository(db);
      db.transaction(() {
        repo.upsert(_installation(version: '1.0.0'));
        repo.upsert(_installation(version: '2.0.0'));
      });
      expect(repo.byTool('nodejs'), hasLength(2));
    });
  });
}
