/// Composition root.
///
/// Everything the application needs is constructed exactly once here and exposed
/// as immutable fields. Widgets never construct services; they read them from
/// Riverpod providers defined in `app/providers.dart`. This keeps the object
/// graph explicit and lets tests build a container with in-memory substitutes.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/database/history_repository.dart';
import 'package:devpilot/core/database/installation_repository.dart';
import 'package:devpilot/core/database/profile_repository.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/logging/log_service.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/core/security/command_policy.dart';
import 'package:devpilot/core/security/manifest_schema.dart';
import 'package:devpilot/core/security/secret_vault.dart';
import 'package:devpilot/core/services/detection_engine.dart';
import 'package:devpilot/core/services/diagnostics_service.dart';
import 'package:devpilot/core/services/download_queue_service.dart';
import 'package:devpilot/core/services/installation_coordinator.dart';
import 'package:devpilot/core/services/manifest_loader.dart';
import 'package:devpilot/core/services/path_manager.dart';
import 'package:devpilot/core/services/process_runner.dart';
import 'package:devpilot/core/services/profile_service.dart';
import 'package:devpilot/core/services/registry_probe.dart';
import 'package:devpilot/core/services/system_environment_service.dart';
import 'package:devpilot/core/services/tool_service.dart';
import 'package:devpilot/core/services/version_service.dart';
import 'package:devpilot/core/utilities/path_utils.dart';

import 'package:devpilot/adapters/package_managers/package_manager_registry.dart';
import 'package:devpilot/adapters/tools/archive_install_provider.dart';

/// Wires all services together.
class DependencyContainer {
  DependencyContainer._({
    required this.rootPath,
    required this.database,
    required this.installationRepository,
    required this.historyRepository,
    required this.profileRepository,
    required this.settingsRepository,
    required this.backupRepository,
    required this.downloadJobRepository,
    required this.versionCatalogueRepository,
    required this.activityLogRepository,
    required this.logService,
    required this.secretVault,
    required this.processRunner,
    required this.environment,
    required this.pathManager,
    required this.manifestLoader,
    required this.detectionEngine,
    required this.registry,
    required this.archiveProvider,
    required this.toolService,
    required this.versionService,
    required this.installationCoordinator,
    required this.downloadQueue,
    required this.diagnosticsService,
    required this.profileService,
    required this.isWindows,
  });

  final String rootPath;
  final DevPilotDatabase database;
  final InstallationRepository installationRepository;
  final HistoryRepository historyRepository;
  final ProfileRepository profileRepository;
  final SettingsRepository settingsRepository;
  final EnvironmentBackupRepository backupRepository;
  final DownloadJobRepository downloadJobRepository;
  final VersionCatalogueRepository versionCatalogueRepository;
  final ActivityLogRepository activityLogRepository;
  final LogService logService;
  final SecretVault secretVault;
  final ProcessRunner processRunner;
  final SystemEnvironmentService environment;
  final PathManager pathManager;
  final ManifestLoader manifestLoader;
  final DetectionEngine detectionEngine;
  final PackageManagerRegistry registry;
  final ArchiveInstallProvider archiveProvider;
  final ToolService toolService;
  final VersionService versionService;
  final InstallationCoordinator installationCoordinator;
  final DownloadQueueService downloadQueue;
  final DiagnosticsService diagnosticsService;
  final ProfileService profileService;
  final bool isWindows;

  /// Boots the application.
  ///
  /// [overrides] allows tests to inject a database path and asset bundle.
  static Future<DependencyContainer> bootstrap({
    String? rootPathOverride,
    String? databasePath,
    AssetBundle? bundle,
    Map<String, String>? environmentOverrides,
  }) async {
    final root = rootPathOverride ?? await _defaultRoot();
    final isWindows = Platform.isWindows;

    // Filesystem layout.
    final logsDirectory = p.join(root, 'logs');
    final operationLogs = p.join(root, 'logs', 'operations');
    final managedRoot = p.join(root, 'tools');
    for (final directory in <String>[root, logsDirectory, operationLogs, managedRoot]) {
      await Directory(directory).create(recursive: true);
    }

    // Database.
    final resolvedDbPath = databasePath ?? p.join(root, 'devpilot.db');
    final database = DevPilotDatabase.open(path: resolvedDbPath);

    // Repositories.
    final installationRepository = InstallationRepository(database);
    final historyRepository = HistoryRepository(database);
    final profileRepository = ProfileRepository(database);
    final settingsRepository = SettingsRepository(database);
    final backupRepository = EnvironmentBackupRepository(database);
    final downloadJobRepository = DownloadJobRepository(database);
    final versionCatalogueRepository = VersionCatalogueRepository(database);
    final activityLogRepository = ActivityLogRepository(database);

    // Logging and security.
    final logService = LogService(
      logDirectory: logsDirectory,
      repository: activityLogRepository,
    );
    await logService.init();
    final vault = SecretVault(
      keyFilePath: SecretVault.defaultKeyPath(root),
    );

    // Process execution.
    final processRunner = ProcessRunner(
      logger: (message) =>
          logService.debug(message, category: LogCategory.process),
    );

    // Environment backend.
    final SystemEnvironmentService environment;
    if (isWindows) {
      final powershell = await _resolvePowerShell(processRunner);
      environment = WindowsEnvironmentService(
        processRunner: processRunner,
        powershellPath: powershell,
      );
    } else {
      environment = EnvironmentOverlayService(overrides: environmentOverrides);
    }

    final pathManager = PathManager(
      environment: environment,
      backups: backupRepository,
      vault: vault,
    );

    // Catalogue and detection.
    final manifestLoader = ManifestLoader(
      bundle: bundle ?? rootBundle,
      schema: const ManifestSchema(),
    );
    final detectionEngine = DetectionEngine(
      processRunner: processRunner,
      registryProbe: RegistryProbe(processRunner: processRunner),
      environment: environmentOverrides ?? const <String, String>{},
    );

    final registry = PackageManagerRegistry(
      processRunner: processRunner,
      // Winget agreement acceptance is an explicit opt-in setting; defaults off.
      wingetAcceptAgreements: settingsRepository.getBool(
        SettingKey.confirmDestructive,
      ) &&
          settingsRepository.getString(SettingKey.defaultProvider) == 'winget-accept',
    );

    final archiveProvider = ArchiveInstallProvider(
      processRunner: processRunner,
      managedRoot: managedRoot,
      shape: const CommandPolicy(),
      powershellPath: isWindows ? 'powershell' : 'pwsh',
    );

    final toolService = ToolService(
      database: database,
      installationRepository: installationRepository,
      historyRepository: historyRepository,
      settingsRepository: settingsRepository,
      manifestLoader: manifestLoader,
      detectionEngine: detectionEngine,
      catalogueRepository: _CatalogueReference(versionCatalogueRepository),
    );
    await toolService.loadCatalogue();

    final versionService = VersionService(
      pathManager: pathManager,
      processRunner: processRunner,
      managedRoot: managedRoot,
      environment: _EnvironmentLookup(environment),
    );

    final installationCoordinator = InstallationCoordinator(
      toolService: toolService,
      registry: registry,
      archiveProvider: archiveProvider,
      installationRepository: installationRepository,
      historyRepository: historyRepository,
      pathManager: pathManager,
      operationLogDirectory: operationLogs,
      managedRoot: managedRoot,
    );

    final downloadQueue = DownloadQueueService(
      coordinator: installationCoordinator,
      repository: downloadJobRepository,
      maxConcurrent: int.tryParse(
            settingsRepository.getString(
              SettingKey.downloadConcurrency,
            ),
          ) ??
          2,
    )..restore();

    final diagnosticsService = DiagnosticsService(
      environment: environment,
      installationRepository: installationRepository,
      pathManager: pathManager,
      manifestsProvider: () => toolService.manifests,
      packageManagerProbe: () async {
        final availability = await registry.probeAll();
        return availability
            .map(
              (a) => _Availability(
                id: a.id,
                name: a.name,
                available: a.available,
                version: a.version,
                reason: a.reason,
              ),
            )
            .toList(growable: false);
      },
    );

    final profileService = ProfileService(
      repository: profileRepository,
      installationRepository: installationRepository,
      toolService: toolService,
      versionService: versionService,
      projectPinRepository: ProjectVersionPinRepository(database),
    );

    logService.info(
      'DevPilot started (root: $root, windows: $isWindows)',
      category: LogCategory.application,
    );

    return DependencyContainer._(
      rootPath: root,
      database: database,
      installationRepository: installationRepository,
      historyRepository: historyRepository,
      profileRepository: profileRepository,
      settingsRepository: settingsRepository,
      backupRepository: backupRepository,
      downloadJobRepository: downloadJobRepository,
      versionCatalogueRepository: versionCatalogueRepository,
      activityLogRepository: activityLogRepository,
      logService: logService,
      secretVault: vault,
      processRunner: processRunner,
      environment: environment,
      pathManager: pathManager,
      manifestLoader: manifestLoader,
      detectionEngine: detectionEngine,
      registry: registry,
      archiveProvider: archiveProvider,
      toolService: toolService,
      versionService: versionService,
      installationCoordinator: installationCoordinator,
      downloadQueue: downloadQueue,
      diagnosticsService: diagnosticsService,
      profileService: profileService,
      isWindows: isWindows,
    );
  }

  static Future<String> _defaultRoot() async {
    if (Platform.isWindows) {
      return WindowsLocations.devPilotRoot();
    }
    try {
      final support = await getApplicationSupportDirectory();
      return p.join(support.path, 'DevPilot');
    } on Object {
      return p.join(Directory.current.path, '.devpilot');
    }
  }

  static Future<String> _resolvePowerShell(ProcessRunner runner) async {
    if (!Platform.isWindows) return 'pwsh';
    for (final candidate in <String>['powershell.exe', 'pwsh.exe']) {
      final resolved = await runner.which(candidate);
      if (resolved != null) return resolved;
    }
    return 'powershell.exe';
  }

  /// Writes a support bundle (settings, tool state and a copy of the database)
  /// next to the data directory and returns its path.
  ///
  /// The bundle deliberately excludes the operation logs, the secret vault key
  /// and any encrypted backup payloads, so sharing it never leaks credentials.
  Future<String> exportSupportBundle() async {
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '-');
    final exportRoot = p.join(rootPath, 'exports');
    final staging = p.join(exportRoot, 'support-$stamp');
    final stagingDir = Directory(staging);
    await stagingDir.create(recursive: true);

    final summary = StringBuffer()
      ..writeln('DevPilot support bundle')
      ..writeln('generated: ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln('platform: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}')
      ..writeln('dart: ${Platform.version}')
      ..writeln('root: $rootPath')
      ..writeln('windowsBackend: $isWindows')
      ..writeln()
      ..writeln('settings:');
    for (final entry in settingsRepository.snapshot().entries) {
      summary.writeln('  ${entry.key} = ${entry.value}');
    }
    summary
      ..writeln()
      ..writeln('tools:');
    for (final installation in installationRepository.all()) {
      summary.writeln(
        '  ${installation.toolId} ${installation.version} '
        '[${installation.source.id}] ${installation.installPath ?? ''}',
      );
    }
    await File(p.join(staging, 'summary.txt')).writeAsString(summary.toString());

    final manifests = manifestsRoot();
    if (manifests != null && Directory(manifests).existsSync()) {
      await _copyTree(Directory(manifests), Directory(p.join(staging, 'manifests')));
    }

    final dbFile = File(database.path);
    if (dbFile.existsSync()) {
      await dbFile.copy(p.join(staging, 'devpilot.db'));
    }

    final archive = '$staging.zip';
    final stagingGlob = p.join(staging, '*');
    if (Platform.isWindows) {
      final result = await processRunner.run(
        ProcessSpec(
          executable: 'powershell.exe',
          arguments: <String>[
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            'Compress-Archive -Path ${_psQuote(stagingGlob)} '
                '-DestinationPath ${_psQuote(archive)} -Force',
          ],
          timeout: const Duration(seconds: 90),
        ),
      );
      if (!result.succeeded) {
        throw DevPilotException('Could not create the support archive: ${result.stderr}');
      }
    } else {
      final result = await processRunner.run(
        ProcessSpec(
          executable: 'zip',
          arguments: <String>['-r', '-q', archive, '.'],
          workingDirectory: staging,
          timeout: const Duration(seconds: 90),
        ),
      );
      if (!result.succeeded) {
        throw DevPilotException('Could not create the support archive: ${result.stderr}');
      }
    }
    await stagingDir.delete(recursive: true);
    return archive;
  }

  static String _psQuote(String value) => "'${value.replaceAll("'", "''")}'";

  String? manifestsRoot() {
    final bundled = p.join(rootPath, 'manifests');
    if (Directory(bundled).existsSync()) return bundled;
    final besideExecutable = p.join(File(Platform.resolvedExecutable).parent.path, 'assets',
        'manifests');
    if (Directory(besideExecutable).existsSync()) return besideExecutable;
    final cwd = p.join(Directory.current.path, 'assets', 'manifests');
    if (Directory(cwd).existsSync()) return cwd;
    return null;
  }

  static Future<void> _copyTree(Directory source, Directory target) async {
    await target.create(recursive: true);
    await for (final entity in source.list(recursive: true)) {
      final relative = entity.path.substring(source.path.length + 1);
      final destination = p.join(target.path, relative);
      if (entity is Directory) {
        await Directory(destination).create(recursive: true);
      } else if (entity is File) {
        await Directory(p.dirname(destination)).create(recursive: true);
        await entity.copy(destination);
      }
    }
  }

  /// Closes the database and queue; called on window close.
  Future<void> dispose() async {
    await downloadQueue.dispose();
    logService.info('DevPilot shutting down.', category: LogCategory.application);
    await logService.dispose();
    database.close();
  }
}

/// Adapts the version catalogue repository to the tool service contract.
class _CatalogueReference implements ToolCategoryReference {
  _CatalogueReference(this._repository);
  final VersionCatalogueRepository _repository;

  @override
  List<String> versionsFor(String toolId) => _repository.versionsFor(toolId);
}

/// Adapts the environment service to the version-service contract.
class _EnvironmentLookup implements SystemEnvironmentLookup {
  _EnvironmentLookup(this._service);
  final SystemEnvironmentService _service;

  @override
  bool get supportsMutation => _service.supportsMutation;
}

/// Availability record used by diagnostics.
class _Availability implements PackageManagerAvailabilityLike {
  _Availability({
    required this.id,
    required this.name,
    required this.available,
    this.version,
    this.reason,
  });

  @override
  final String id;
  @override
  final String name;
  @override
  final bool available;
  @override
  final String? version;
  @override
  final String? reason;
}
