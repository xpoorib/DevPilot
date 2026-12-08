/// Version discovery, activation and rollback.
///
/// Two strategies exist and are applied per tool, never globally:
///
/// 1. **Managed directories** (`managed_archive`): DevPilot installs each
///    version into `<root>/<tool>/<version>` and points the user PATH at the
///    active version. It owns both directories and shims, so removal and
///    rollback are safe.
/// 2. **Delegated switching** (`delegated`): tools that already ship a version
///    manager (rustup, nvm, fvm, dotnet global.json) keep ownership. DevPilot
///    detects versions and runs the vendor command *after* explicit
///    confirmation, and never edits PATH.
///
/// Anything else is `read_only`: DevPilot can observe and verify but not
/// pretend to switch versions.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/path_manager.dart';
import 'package:devpilot/core/services/process_runner.dart';
import 'package:devpilot/core/utilities/path_utils.dart';
import 'package:devpilot/core/utilities/version_comparator.dart';

/// How versions are switched for a tool.
enum VersionStrategy {
  managedArchive('managed_archive', 'DevPilot managed folders + user PATH'),
  delegated('delegated', 'Delegated to the vendor version manager'),
  readOnly('read_only', 'Read-only (inspect and verify only)');

  const VersionStrategy(this.id, this.label);

  final String id;
  final String label;
}

/// Describes a tool's version management capabilities.
class VersionStrategyInfo {
  const VersionStrategyInfo({
    required this.strategy,
    required this.description,
    this.delegateCommand,
    this.delegateExecutable,
    this.delegateArguments = const <String>[],
    this.notes,
  });

  final VersionStrategy strategy;
  final String description;

  /// For delegated strategies: the executable to invoke.
  final String? delegateExecutable;

  /// Arguments template; `{version}` is replaced by the target version.
  final List<String> delegateArguments;

  /// Documentation of the vendor command that will be run.
  final List<String>? delegateCommand;

  final String? notes;
}

/// A version known to be available for a tool.
class VersionCandidate {
  const VersionCandidate({
    required this.version,
    required this.source,
    this.providerId,
    this.isInstalled = false,
    this.isActive = false,
    this.installPath,
    this.releaseUrl,
  });

  final String version;

  /// `installed`, `managed`, `provider_catalogue`, `delegated`.
  final String source;

  final String? providerId;
  final bool isInstalled;
  final bool isActive;
  final String? installPath;
  final String? releaseUrl;
}

/// Service that switches versions per strategy.
class VersionService {
  VersionService({
    required this.pathManager,
    required this.processRunner,
    required this.managedRoot,
    required this.environment,
  });

  final PathManager pathManager;
  final ProcessRunner processRunner;
  final String managedRoot;
  final SystemEnvironmentLookup environment;

  /// Strategy metadata for tools with special handling.
  static const Map<String, VersionStrategyInfo> strategyOverrides = <String, VersionStrategyInfo>{
    'rust_toolchain': VersionStrategyInfo(
      strategy: VersionStrategy.delegated,
      description:
          'Rust toolchains are managed by rustup. DevPilot lists installed toolchains and runs '
          'the vendor command to switch the default or a directory override.',
      delegateExecutable: 'rustup',
      delegateArguments: <String>['default', '{version}'],
      delegateCommand: <String>['rustup', 'default', '<toolchain>'],
    ),
    'nodejs': VersionStrategyInfo(
      strategy: VersionStrategy.delegated,
      description:
          'Node.js versions are managed by nvm-windows when it is installed. Otherwise DevPilot '
          'can manage isolated Node.js archives itself.',
      delegateExecutable: 'nvm',
      delegateArguments: <String>['use', '{version}'],
      delegateCommand: <String>['nvm', 'use', '<version>'],
      notes: 'Delegated to nvm-windows to avoid conflicting sam.exe shims.',
    ),
    'flutter_sdk': VersionStrategyInfo(
      strategy: VersionStrategy.delegated,
      description:
          'Flutter SDK versions are best managed with FVM. DevPilot detects FVM versions and can '
          'delegate switching to it.',
      delegateExecutable: 'fvm',
      delegateArguments: <String>['use', '{version}'],
      delegateCommand: <String>['fvm', 'use', '<version>'],
    ),
    'dotnet_sdk': VersionStrategyInfo(
      strategy: VersionStrategy.delegated,
      description:
          '.NET SDKs are side-by-side by design. Project selection uses global.json, which '
          'DevPilot writes only with explicit confirmation.',
      notes: 'Use the project version pin to write a global.json for a project folder.',
    ),
    'go_sdk': VersionStrategyInfo(
      strategy: VersionStrategy.readOnly,
      description:
          'Go selects toolchains through the go.mod toolchain directive. The installed Go version '
          'is observed, not switched by DevPilot.',
    ),
    'java_jdk': VersionStrategyInfo(
      strategy: VersionStrategy.readOnly,
      description:
          'JDKs coexist. JAVA_HOME and PATH changes are performed from Environment Variables with '
          'backups; DevPilot does not silently repoint them.',
    ),
  };

  /// Returns the strategy for [toolId], defaulting to managed archives when the
  /// tool has an archive provider and read-only otherwise.
  VersionStrategyInfo strategyFor(String toolId, {required bool hasArchiveProvider}) {
    final override = strategyOverrides[toolId];
    if (override != null) return override;
    if (hasArchiveProvider) {
      return const VersionStrategyInfo(
        strategy: VersionStrategy.managedArchive,
        description:
            'DevPilot installs each version into an isolated folder and points the user PATH at '
            'the active version. Nothing outside the DevPilot root is modified.',
      );
    }
    return const VersionStrategyInfo(
      strategy: VersionStrategy.readOnly,
      description:
          'This tool does not expose a supported version-switching mechanism on Windows. '
          'DevPilot can detect, verify and document it.',
    );
  }

  /// Lists installed versions found on disk in the managed root.
  List<String> managedVersionsOnDisk(String toolId) {
    final toolRoot = p.join(managedRoot, toolId);
    final directories = Directory(toolRoot);
    if (!directories.existsSync()) return const <String>[];
    final versions = <String>[];
    for (final entity in directories.listSync().whereType<Directory>()) {
      final name = p.basename(entity.path);
      if (PathValidator.looksLikeVersion(name)) versions.add(name);
    }
    return sortVersions(versions, descending: true);
  }

  /// Compares available versions and classifies them for the UI.
  List<VersionCandidate> buildCandidates({
    required String toolId,
    required List<ToolInstallation> installations,
    required List<String> catalogueVersions,
    String? activeVersion,
    Map<String, String> providerByVersion = const <String, String>{},
  }) {
    final candidates = <String, VersionCandidate>{};
    for (final installation in installations) {
      candidates[installation.version] = VersionCandidate(
        version: installation.version,
        source: installation.managedByDevPilot ? 'managed' : 'installed',
        isInstalled: true,
        isActive: installation.version == activeVersion,
        installPath: installation.installPath,
        providerId: installation.providerId,
      );
    }
    for (final version in catalogueVersions) {
      final existing = candidates[version];
      if (existing != null) {
        candidates[version] = VersionCandidate(
          version: version,
          source: existing.source,
          providerId: providerByVersion[version] ?? existing.providerId,
          isInstalled: true,
          isActive: existing.isActive,
          installPath: existing.installPath,
          releaseUrl: existing.releaseUrl,
        );
      } else {
        candidates[version] = VersionCandidate(
          version: version,
          source: 'provider_catalogue',
          providerId: providerByVersion[version],
          releaseUrl: providerByVersion[version] == null ? null : null,
        );
      }
    }
    final list = candidates.values.toList()
      ..sort((a, b) => compareVersionStrings(b.version, a.version));
    return list;
  }

  /// Activates a DevPilot-managed [version] of [toolId].
  ///
  /// Returns the PATH backup id created by the change.
  Future<int?> activateManaged({
    required String toolId,
    required String version,
    required String executableDirectory,
    String? additionalPathDirectory,
  }) async {
    final toolRoot = p.join(managedRoot, toolId);
    final installPath = p.join(toolRoot, version);
    PathValidator.assertInside(installPath, managedRoot, operation: 'activate');
    if (!Directory(installPath).existsSync()) {
      throw InstallationNotFoundException('$toolId@$version');
    }
    final candidates = <String>[
      executableDirectory,
      if (additionalPathDirectory != null) additionalPathDirectory,
    ];
    String? existing = null;
    for (final candidate in candidates) {
      final resolved = p.isAbsolute(candidate) ? candidate : p.join(installPath, candidate);
      if (Directory(resolved).existsSync()) {
        existing = resolved;
        break;
      }
    }
    if (existing == null) {
      throw InstallationNotFoundException('executable directory for $toolId@$version');
    }
    if (!environment.supportsMutation) {
      throw const UnsupportedPlatformException('switch the active PATH entry');
    }
    final backupId = await pathManager.addDirectory(
      EnvironmentScope.user,
      existing,
      prepend: true,
      reason: 'Activate $toolId $version',
    );
    processRunner.invalidateWhichCache();
    return backupId;
  }

  /// Runs a delegated vendor switch command for [version].
  Future<ProcessResultData> delegatedSwitch(
    VersionStrategyInfo strategy,
    String version,
  ) async {
    final executable = strategy.delegateExecutable;
    if (executable == null) {
      throw const ValidationException('This tool has no delegated version manager.');
    }
    final arguments = strategy.delegateArguments
        .map((argument) => argument.replaceAll('{version}', version))
        .toList(growable: false);
    final result = await processRunner.run(
      ProcessSpec(
        executable: executable,
        arguments: arguments,
        timeout: const Duration(seconds: 90),
      ),
    );
    processRunner.invalidateWhichCache();
    if (!result.succeeded) {
      throw ProcessExecutionException(
        'The vendor version command failed.',
        exitCode: result.exitCode,
        stderr: result.stderr,
      );
    }
    return result;
  }

  /// Writes a `.devpilot/versions.json` marker in a project folder.
  Future<String> writeProjectMarker(
    String projectPath,
    Map<String, String> pins,
  ) async {
    final validated = PathValidator.validate(projectPath, field: 'project path');
    if (!Directory(validated).existsSync()) {
      throw const PathValidationException('The selected project folder does not exist.');
    }
    final directory = Directory(p.join(validated, '.devpilot'));
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, 'versions.json'));
    final payload = <String, Object?>{
      'schema': 'devpilot.project-versions.v1',
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'tools': pins,
    };
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    return file.path;
  }

  /// Removes a managed version directory, refusing paths outside the root.
  Future<bool> removeManaged({required String toolId, required String version}) async {
    final installPath = p.join(managedRoot, toolId, version);
    PathValidator.assertInside(installPath, managedRoot, operation: 'remove');
    final directory = Directory(installPath);
    if (!directory.existsSync()) return false;
    try {
      await directory.delete(recursive: true);
      return !directory.existsSync();
    } on FileSystemException {
      return false;
    }
  }
}

/// Minimal environment capability surface used by [VersionService].
abstract class SystemEnvironmentLookup {
  bool get supportsMutation;
}

/// Logs version operations to the operation log.
extension VersionLogging on OperationLog {
  void versionAction(String toolId, String action, String detail) =>
      line('version $toolId $action: $detail');
}
