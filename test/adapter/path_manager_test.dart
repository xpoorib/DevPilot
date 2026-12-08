import 'dart:io';

import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/security/secret_vault.dart';
import 'package:devpilot/core/services/path_manager.dart';
import 'package:devpilot/core/services/system_environment_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// An in-memory environment backend that behaves like the Windows registry:
/// writes are only applied after a backup has been persisted by PathManager.
class _FakeEnvironment implements SystemEnvironmentService {
  _FakeEnvironment({Map<String, String>? initial})
      : _values = <String, String>{...?initial};

  final Map<String, String> _values;
  int writeCount = 0;

  @override
  bool get supportsMutation => true;

  @override
  String get backendLabel => 'test';

  @override
  Future<String?> read(EnvironmentScope scope, String name) async => _values[name];

  @override
  Future<Map<String, String>> enumerate(EnvironmentScope scope) async =>
      Map<String, String>.from(_values);

  @override
  Future<void> write(
    EnvironmentScope scope,
    Map<String, String?> variables, {
    required Map<String, String?> previousValues,
    required String reason,
  }) async {
    writeCount++;
    variables.forEach((key, value) {
      if (value == null) {
        _values.remove(key);
      } else {
        _values[key] = value;
      }
    });
  }

  @override
  Future<void> delete(
    EnvironmentScope scope,
    List<String> names, {
    required Map<String, String?> previousValues,
    required String reason,
  }) async {
    writeCount++;
    for (final name in names) {
      _values.remove(name);
    }
  }

  @override
  Future<PathAnalysis> analysePath(EnvironmentScope scope) async =>
      analysePathValue(_values['PATH'] ?? '', scope);

  @override
  Future<bool> isElevated() async => false;

  @override
  List<String> processPathEntries() =>
      (_values['PATH'] ?? '').split(Platform.isWindows ? ';' : ':');
}

void main() {
  late Directory sandbox;
  late DevPilotDatabase database;
  late _FakeEnvironment environment;
  late PathManager pathManager;

  void useEnvironment(Map<String, String> initial) {
    environment = _FakeEnvironment(initial: initial);
    pathManager = PathManager(
      environment: environment,
      backups: EnvironmentBackupRepository(database),
      vault: SecretVault(keyFilePath: p.join(sandbox.path, 'vault.key')),
    );
  }

  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('devpilot_path_manager');
    database = DevPilotDatabase.inMemory();
    useEnvironment(const <String, String>{});
  });

  tearDown(() {
    database.close();
    if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
  });

  group('addDirectory', () {
    test('appends a directory and records an encrypted backup', () async {
      final tools = Directory(p.join(sandbox.path, 'tools'))..createSync();
      final backupId = await pathManager.addDirectory(
        EnvironmentScope.user,
        tools.path,
        reason: 'Add tool directory',
      );

      expect(backupId, isNotNull);
      expect(await environment.read(EnvironmentScope.user, 'PATH'), tools.path);

      final backups = EnvironmentBackupRepository(database);
      expect(backups.recent().single.id, backupId);
      expect(backups.recent().single.reason, 'Add tool directory');
      // Metadata never carries decrypted variables; the payload is ciphertext
      // and must not contain the raw path.
      final payload = backups.encryptedPayload(backupId!);
      expect(payload, isNotNull);
      expect(payload, startsWith('dpv1:'));
      expect(payload, isNot(contains('tools')));
    });

    test('prepend puts the directory first (used for version switching)', () async {
      final first = Directory(p.join(sandbox.path, 'v1'))..createSync();
      final second = Directory(p.join(sandbox.path, 'v2'))..createSync();
      await pathManager.addDirectory(EnvironmentScope.user, first.path);
      await pathManager.addDirectory(EnvironmentScope.user, second.path, prepend: true);

      final path = await environment.read(EnvironmentScope.user, 'PATH');
      expect(path!.split(Platform.isWindows ? ';' : ':').first, second.path);
      expect(path, contains(first.path));
    });

    test('is idempotent: adding an existing entry changes nothing', () async {
      final tools = Directory(p.join(sandbox.path, 'tools'))..createSync();
      await pathManager.addDirectory(EnvironmentScope.user, tools.path);
      final writesAfterFirst = environment.writeCount;

      final second = await pathManager.addDirectory(EnvironmentScope.user, tools.path);
      expect(second, isNull);
      expect(environment.writeCount, writesAfterFirst);
    });

    test('rejects an empty directory', () async {
      expect(
        () => pathManager.addDirectory(EnvironmentScope.user, '   '),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('removeEntries', () {
    test('removes a directory and keeps the rest', () async {
      final keep = Directory(p.join(sandbox.path, 'keep'))..createSync();
      final drop = Directory(p.join(sandbox.path, 'drop'))..createSync();
      await pathManager.addDirectory(EnvironmentScope.user, keep.path);
      await pathManager.addDirectory(EnvironmentScope.user, drop.path);

      final backupId = await pathManager.removeEntries(
        EnvironmentScope.user,
        <String>[drop.path],
      );
      expect(backupId, isNotNull);
      final path = await environment.read(EnvironmentScope.user, 'PATH');
      expect(path, contains(keep.path));
      expect(path, isNot(contains(drop.path)));
    });

    test('refuses to remove every PATH entry', () async {
      final only = Directory(p.join(sandbox.path, 'only'))..createSync();
      await pathManager.addDirectory(EnvironmentScope.user, only.path);
      expect(
        () => pathManager.removeEntries(EnvironmentScope.user, <String>[only.path]),
        throwsA(isA<ValidationException>()),
      );
      // The failed removal must not have mutated the environment.
      expect(await environment.read(EnvironmentScope.user, 'PATH'), only.path);
    });
  });

  group('deduplicate and pruneMissing', () {
    test('deduplicate collapses repeated entries to one', () async {
      final tools = Directory(p.join(sandbox.path, 'tools'))..createSync();
      final separator = Platform.isWindows ? ';' : ':';
      useEnvironment(<String, String>{
        'PATH': <String>[tools.path, tools.path, tools.path].join(separator),
      });

      final backupId = await pathManager.deduplicate(EnvironmentScope.user);
      expect(backupId, isNotNull);
      final analysis = analysePathValue(
        (await environment.read(EnvironmentScope.user, 'PATH'))!,
        EnvironmentScope.user,
      );
      expect(analysis.duplicateCount, 0);
    });

    test('pruneMissing removes only directories that no longer exist', () async {
      final present = Directory(p.join(sandbox.path, 'present'))..createSync();
      final gone = p.join(sandbox.path, 'gone');
      final separator = Platform.isWindows ? ';' : ':';
      useEnvironment(<String, String>{
        'PATH': <String>[present.path, gone].join(separator),
      });

      await pathManager.pruneMissing(EnvironmentScope.user, missingEntries: <String>[gone]);
      final path = await environment.read(EnvironmentScope.user, 'PATH');
      expect(path, contains(present.path));
      expect(path, isNot(contains(gone)));
    });

    test('a healthy PATH produces no backup and no write', () async {
      final tools = Directory(p.join(sandbox.path, 'tools'))..createSync();
      await pathManager.addDirectory(EnvironmentScope.user, tools.path);
      final writes = environment.writeCount;
      expect(await pathManager.deduplicate(EnvironmentScope.user), isNull);
      expect(environment.writeCount, writes);
    });
  });

  group('restore', () {
    test('restoring a backup reverts to the pre-change PATH', () async {
      final original = Directory(p.join(sandbox.path, 'original'))..createSync();
      final added = Directory(p.join(sandbox.path, 'added'))..createSync();
      await pathManager.addDirectory(EnvironmentScope.user, original.path);
      final backupId = await pathManager.addDirectory(EnvironmentScope.user, added.path);

      expect(await environment.read(EnvironmentScope.user, 'PATH'), contains(added.path));

      await pathManager.restore(backupId!);
      final restored = await environment.read(EnvironmentScope.user, 'PATH');
      expect(restored, original.path);
      expect(restored, isNot(contains(added.path)));
    });

    test('restoring an unknown backup id fails loudly', () async {
      await expectLater(
        pathManager.restore(9999),
        throwsA(isA<InstallationNotFoundException>()),
      );
    });

    test('the restored backup is marked as restored', () async {
      final tools = Directory(p.join(sandbox.path, 'tools'))..createSync();
      final backupId = await pathManager.addDirectory(EnvironmentScope.user, tools.path);
      await pathManager.restore(backupId!);
      final backup = EnvironmentBackupRepository(database)
          .recent()
          .firstWhere((b) => b.id == backupId);
      expect(backup.restoredAt, isNotNull);
    });
  });
}
