import 'dart:io';

import 'package:devpilot/adapters/package_managers/package_manager_registry.dart';
import 'package:devpilot/adapters/tools/archive_install_provider.dart';
import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/database/history_repository.dart';
import 'package:devpilot/core/database/installation_repository.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/security/secret_vault.dart';
import 'package:devpilot/core/services/detection_engine.dart';
import 'package:devpilot/core/services/installation_coordinator.dart';
import 'package:devpilot/core/services/manifest_loader.dart';
import 'package:devpilot/core/services/path_manager.dart';
import 'package:devpilot/core/services/process_runner.dart';
import 'package:devpilot/core/services/registry_probe.dart';
import 'package:devpilot/core/services/system_environment_service.dart';
import 'package:devpilot/core/services/tool_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Resolves the package root by walking up until `pubspec.yaml` is found.
String _packageRoot() {
  var directory = Directory.current.absolute;
  for (var depth = 0; depth < 6; depth++) {
    if (File(p.join(directory.path, 'pubspec.yaml')).existsSync()) {
      return directory.path;
    }
    final parent = directory.parent;
    if (parent.path == directory.path) break;
    directory = parent;
  }
  return Directory.current.path;
}

/// Serves the real bundled manifests from the repository working tree so tests
/// validate exactly the catalogue that ships with the app.
class _DiskBundle extends CachingAssetBundle {
  _DiskBundle(this.root);

  final String root;

  @override
  Future<ByteData> load(String key) async {
    final bytes = await _file(key).readAsBytes();
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async => _file(key).readAsString();

  File _file(String key) {
    final relative = key.startsWith('assets/') ? key.substring('assets/'.length) : key;
    return File(p.join(root, 'assets', relative));
  }
}

class _FakeEnvironment implements SystemEnvironmentService {
  _FakeEnvironment();

  final Map<String, String> values = <String, String>{};

  @override
  bool get supportsMutation => true;

  @override
  String get backendLabel => 'test';

  @override
  Future<String?> read(EnvironmentScope scope, String name) async => values[name];

  @override
  Future<Map<String, String>> enumerate(EnvironmentScope scope) async =>
      Map<String, String>.from(values);

  @override
  Future<void> write(
    EnvironmentScope scope,
    Map<String, String?> variables, {
    required Map<String, String?> previousValues,
    required String reason,
  }) async {
    variables.forEach((key, value) {
      if (value == null) {
        values.remove(key);
      } else {
        values[key] = value;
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
    for (final name in names) {
      values.remove(name);
    }
  }

  @override
  Future<PathAnalysis> analysePath(EnvironmentScope scope) async =>
      analysePathValue(values['PATH'] ?? '', scope);

  @override
  Future<bool> isElevated() async => false;

  @override
  List<String> processPathEntries() =>
      (values['PATH'] ?? '').split(Platform.isWindows ? ';' : ':');
}

void main() {
  late Directory sandbox;
  late DevPilotDatabase database;
  late InstallationRepository installations;
  late HistoryRepository history;
  late InstallationCoordinator coordinator;
  late ToolService toolService;
  late _FakeEnvironment environment;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sandbox = Directory.systemTemp.createTempSync('devpilot_coordinator');
    database = DevPilotDatabase.inMemory();
    installations = InstallationRepository(database);
    history = HistoryRepository(database);
    environment = _FakeEnvironment();

    final bundle = _DiskBundle(_packageRoot());
    final loader = ManifestLoader(bundle: bundle);
    final detection = DetectionEngine(
      processRunner: ProcessRunner(),
      registryProbe: RegistryProbe(processRunner: ProcessRunner()),
    );
    final runner = ProcessRunner();

    toolService = ToolService(
      database: database,
      installationRepository: installations,
      historyRepository: history,
      settingsRepository: SettingsRepository(database),
      manifestLoader: loader,
      detectionEngine: detection,
      catalogueRepository: _NoCatalogue(),
    );
    await toolService.loadCatalogue();

    final pathManager = PathManager(
      environment: environment,
      backups: EnvironmentBackupRepository(database),
      vault: SecretVault(keyFilePath: p.join(sandbox.path, 'vault.key')),
    );

    coordinator = InstallationCoordinator(
      toolService: toolService,
      registry: PackageManagerRegistry(processRunner: runner),
      archiveProvider: ArchiveInstallProvider(
        processRunner: runner,
        managedRoot: p.join(sandbox.path, 'tools'),
      ),
      installationRepository: installations,
      historyRepository: history,
      pathManager: pathManager,
      operationLogDirectory: p.join(sandbox.path, 'logs'),
      managedRoot: p.join(sandbox.path, 'tools'),
    );
  });

  tearDown(() {
    database.close();
    if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
  });

  group('request validation', () {
    test('unknown tool ids are rejected', () async {
      await expectLater(
        coordinator.install(
          const InstallRequest(toolId: 'does_not_exist', providerId: 'any'),
        ),
        throwsA(isA<InstallationNotFoundException>()),
      );
    });

    test('unknown provider ids are rejected', () async {
      await expectLater(
        coordinator.install(
          const InstallRequest(toolId: 'nodejs', providerId: 'not-a-provider'),
        ),
        throwsA(isA<ValidationException>()),
      );
    });

    test('unsafe version strings never reach a provider', () async {
      for (final version in <String>['../../etc', 'latest', '1.0; rm -rf /', '']) {
        await expectLater(
          coordinator.install(
            InstallRequest(toolId: 'nodejs', providerId: 'winget-node-lts', version: version),
          ),
          throwsA(isA<ValidationException>()),
          reason: 'version "$version"',
        );
      }
    });

    test('an undeclared provider is refused before any work starts', () async {
      // typescript declares no providers at all: whichever id is asked for,
      // resolution fails and nothing is spawned or written.
      await expectLater(
        coordinator.install(
          const InstallRequest(toolId: 'typescript', providerId: 'winget-node-lts'),
        ),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.message,
            'message',
            contains('is not declared by TypeScript'),
          ),
        ),
      );
      expect(installations.all(), isEmpty);
    });
  });

  group('overwrite protection', () {
    test('an existing managed version is never overwritten implicitly', () async {
      final installed = Directory(p.join(sandbox.path, 'tools', 'nodejs', '20.11.1'))
        ..createSync(recursive: true);
      final outcome = await coordinator.install(
        const InstallRequest(
          toolId: 'nodejs',
          providerId: 'nodejs-nvm-windows',
          version: '20.11.1',
        ),
      );
      expect(outcome.success, isFalse);
      expect(outcome.message, contains('already installed'));
      expect(installed.existsSync(), isTrue);
      // No process may have been started: the guard returns before any work.
      expect(installed.listSync(), isEmpty);
    });
  });

  group('uninstall guard', () {
    test('refuses to uninstall a system install DevPilot did not create', () async {
      final detected = installations.upsert(
        ToolInstallation(
          toolId: 'nodejs',
          version: '20.11.1',
          installPath: r'C:\Program Files\nodejs',
          executablePath: r'C:\Program Files\nodejs\node.exe',
          source: InstallationSource.detected,
          detectedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      await expectLater(
        coordinator.uninstallManaged(detected),
        throwsA(isA<ValidationException>()),
      );
    });

    test('refuses to delete a managed installation whose folder is outside root', () async {
      final outside = Directory(p.join(sandbox.path, 'outside'))..createSync();
      final record = installations.upsert(
        ToolInstallation(
          toolId: 'nodejs',
          version: '20.11.1',
          installPath: outside.path,
          executablePath: p.join(outside.path, 'node.exe'),
          source: InstallationSource.managed,
          managedByDevPilot: true,
          detectedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      await expectLater(
        coordinator.uninstallManaged(record),
        throwsA(isA<PathValidationException>()),
      );
      expect(outside.existsSync(), isTrue);
    });
  });

  group('history and logs', () {
    test('no history row claims success for a refused install', () async {
      final outcome = await coordinator.install(
        const InstallRequest(
          toolId: 'nodejs',
          providerId: 'nodejs-nvm-windows',
          version: '20.11.1',
        ),
      );
      expect(outcome.success, isFalse);
      // The overwrite guard returns before creating a log; validation failures
      // throw with no side effects. Either way, no history row should claim
      // success.
      final entries = history.recent(limit: 10);
      expect(
        entries.where((entry) => entry.status == OperationStatus.succeeded),
        isEmpty,
      );
    });
  });
}

class _NoCatalogue implements ToolCategoryReference {
  @override
  List<String> versionsFor(String toolId) => const <String>[];
}
