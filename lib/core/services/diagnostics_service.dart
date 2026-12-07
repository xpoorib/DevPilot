/// Diagnostics engine.
///
/// Every check reads real state (filesystem, PATH, database, process probes) and
/// produces findings with evidence and *optional* repairs. Repairs are never
/// applied automatically.
library;

import 'dart:io';


import 'package:devpilot/core/database/installation_repository.dart';
import 'package:devpilot/core/models/diagnostics.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/services/path_manager.dart';
import 'package:devpilot/core/services/system_environment_service.dart';
import 'package:devpilot/core/utilities/path_utils.dart';
import 'package:devpilot/core/utilities/version_comparator.dart';

/// Package-manager availability used by the dependency checks.
typedef PackageManagerProbe = Future<List<PackageManagerAvailabilityLike>> Function();

/// Minimal shape the diagnostics need from package-manager availability.
abstract class PackageManagerAvailabilityLike {
  String get id;
  String get name;
  bool get available;
  String? get version;
  String? get reason;
}

/// Runs all diagnostics.
class DiagnosticsService {
  DiagnosticsService({
    required this.environment,
    required this.installationRepository,
    required this.pathManager,
    required this.manifestsProvider,
    required this.packageManagerProbe,
    this.clock = DateTime.now,
  });

  final SystemEnvironmentService environment;
  final InstallationRepository installationRepository;
  final PathManager pathManager;
  final List<ToolManifest> Function() manifestsProvider;
  final PackageManagerProbe packageManagerProbe;
  final DateTime Function() clock;

  /// Runs every check and returns a report.
  Future<DiagnosticsReport> run({required List<ToolInstallation> managedInstallations}) async {
    final started = clock();
    final findings = <DiagnosticFinding>[];
    var checksRun = 0;

    final userPath = await environment.analysePath(EnvironmentScope.user);
    checksRun++;
    findings.addAll(_checkDuplicatePath(userPath));

    checksRun++;
    findings.addAll(_checkMissingPathEntries(userPath));

    final manifests = manifestsProvider();

    checksRun++;
    findings.addAll(_checkInvalidExecutables());

    checksRun++;
    findings.addAll(_checkBrokenManagedInstallations(managedInstallations));

    checksRun++;
    findings.addAll(_checkConflictingVersions(manifests));

    checksRun++;
    findings.addAll(_checkMissingDependencies(manifests));

    checksRun++;
    findings.addAll(await _checkPackageManagers());

    checksRun++;
    findings.addAll(_checkMissingToolchainPrerequisites(manifests));

    checksRun++;
    findings.addAll(_checkReadOnlyPlatform());

    // Stable ordering: critical → info, then title.
    findings.sort((a, b) {
      final bySeverity = b.severity.index.compareTo(a.severity.index);
      if (bySeverity != 0) return bySeverity;
      return a.title.compareTo(b.title);
    });

    return DiagnosticsReport(
      generatedAt: started,
      findings: findings,
      checksRun: checksRun,
      duration: clock().difference(started),
    );
  }

  List<DiagnosticFinding> _checkDuplicatePath(PathAnalysis analysis) {
    if (analysis.duplicateCount == 0) return const <DiagnosticFinding>[];
    return <DiagnosticFinding>[
      DiagnosticFinding(
        id: 'path.duplicates',
        title: 'Duplicate PATH entries',
        description:
            '${analysis.duplicateCount} PATH ${analysis.duplicateCount == 1 ? 'entry is' : 'entries are'} '
            'listed more than once. Duplicates slow down command resolution and make PATH harder to audit.',
        severity: DiagnosticSeverity.warning,
        category: 'path',
        evidence: analysis.duplicateValues.take(8).toList(growable: false),
        repairs: <RepairAction>[
          RepairAction(
            kind: RepairKind.deduplicatePath,
            label: 'Remove duplicates from the user PATH',
            description:
                'Keeps the first occurrence of each entry. A backup is created before the change.',
            isDestructive: true,
            payload: <String, Object?>{'scope': analysis.scope.id},
          ),
        ],
      ),
    ];
  }

  List<DiagnosticFinding> _checkMissingPathEntries(PathAnalysis analysis) {
    if (analysis.missingCount == 0) return const <DiagnosticFinding>[];
    return <DiagnosticFinding>[
      DiagnosticFinding(
        id: 'path.missing',
        title: 'PATH entries that no longer exist',
        description:
            '${analysis.missingCount} PATH ${analysis.missingCount == 1 ? 'entry points' : 'entries point'} '
            'to a directory that is not present on disk. This commonly happens after uninstalling a tool manually.',
        severity: DiagnosticSeverity.info,
        category: 'path',
        evidence: analysis.missingValues.take(8).toList(growable: false),
        repairs: <RepairAction>[
          RepairAction(
            kind: RepairKind.pruneMissingPathEntries,
            label: 'Remove missing entries from the user PATH',
            description: 'A backup is created before the change.',
            isDestructive: true,
            payload: <String, Object?>{
              'scope': analysis.scope.id,
              'entries': analysis.missingValues,
            },
          ),
        ],
      ),
    ];
  }

  List<DiagnosticFinding> _checkInvalidExecutables() {
    final findings = <DiagnosticFinding>[];
    final missing = <String>[];
    for (final installation in installationRepository.all()) {
      final executable = installation.executablePath;
      if (executable == null || executable.isEmpty) continue;
      if (!File(executable).existsSync()) {
        missing.add('${installation.toolId} ${installation.version}: $executable');
      }
    }
    if (missing.isEmpty) return findings;
    findings.add(
      DiagnosticFinding(
        id: 'installation.invalid_executable',
        title: 'Recorded executable paths are missing',
        description:
            '${missing.length} installation ${missing.length == 1 ? 'record' : 'records'} point to an executable '
            'that no longer exists. Re-scanning the affected tools refreshes the database.',
        severity: DiagnosticSeverity.error,
        category: 'installation',
        evidence: missing.take(10).toList(growable: false),
        repairs: <RepairAction>[
          const RepairAction(
            kind: RepairKind.redetectTool,
            label: 'Re-scan affected tools',
            description: 'Runs detection again for each affected tool.',
            payload: <String, Object?>{'all': true},
          ),
        ],
      ),
    );
    return findings;
  }

  List<DiagnosticFinding> _checkBrokenManagedInstallations(List<ToolInstallation> managed) {
    final findings = <DiagnosticFinding>[];
    final broken = <String>[];
    for (final installation in managed) {
      final path = installation.installPath;
      if (path == null || path.isEmpty) continue;
      if (!Directory(path).existsSync()) {
        broken.add('${installation.toolId} ${installation.version}: $path');
      }
    }
    if (broken.isEmpty) return findings;
    findings.add(
      DiagnosticFinding(
        id: 'installation.broken_managed',
        title: 'DevPilot-managed installation is missing from disk',
        description:
            '${broken.length} managed ${broken.length == 1 ? 'installation is' : 'installations are'} recorded but '
            'the folder no longer exists. The database entry can be removed; no files are deleted.',
        severity: DiagnosticSeverity.error,
        category: 'installation',
        evidence: broken.take(10).toList(growable: false),
      ),
    );
    return findings;
  }

  List<DiagnosticFinding> _checkConflictingVersions(List<ToolManifest> manifests) {
    final findings = <DiagnosticFinding>[];
    for (final manifest in manifests) {
      final installations = installationRepository.byTool(manifest.id);
      if (installations.length < 2) continue;
      final active = installations.where((i) => i.isActive).toList();
      if (active.length > 1) {
        findings.add(
          DiagnosticFinding(
            id: 'version.multiple_active.${manifest.id}',
            title: 'Multiple active versions: ${manifest.name}',
            description:
                'More than one ${manifest.name} installation is flagged as active. Only one should be active.',
            severity: DiagnosticSeverity.error,
            category: 'version',
            toolId: manifest.id,
            evidence: active
                .map((i) => '${i.version} → ${i.installPath ?? i.executablePath ?? 'unknown'}')
                .toList(growable: false),
          ),
        );
      }
      // Two installations from different locations with the same version are a
      // classic cause of "the wrong compiler ran".
      final byVersion = <String, List<ToolInstallation>>{};
      for (final installation in installations) {
        byVersion.putIfAbsent(installation.version, () => <ToolInstallation>[]).add(installation);
      }
      for (final entry in byVersion.entries) {
        if (entry.value.length < 2) continue;
        final paths = entry.value
            .map((i) => i.executablePath ?? i.installPath ?? 'unknown')
            .toSet();
        if (paths.length < 2) continue;
        findings.add(
          DiagnosticFinding(
            id: 'version.shadowed.${manifest.id}.${entry.key}',
            title: 'Duplicate ${entry.key} installations of ${manifest.name}',
            description:
                'Version ${entry.key} exists in more than one location. Whichever appears first on PATH wins, '
                'which can be surprising. Remove the unused copy from its own manager.',
            severity: DiagnosticSeverity.warning,
            category: 'version',
            toolId: manifest.id,
            evidence: paths.take(6).toList(growable: false),
          ),
        );
      }
    }
    return findings;
  }

  List<DiagnosticFinding> _checkMissingDependencies(List<ToolManifest> manifests) {
    final findings = <DiagnosticFinding>[];
    for (final manifest in manifests) {
      final isInstalled = installationRepository.byTool(manifest.id).isNotEmpty;
      // Only report missing dependencies for tools the user actually has, or
      // for frameworks' declared requirements; otherwise every entry would warn.
      if (!isInstalled) continue;
      for (final dependency in manifest.dependencies) {
        if (dependency.optional) continue;
        final dependencyInstalled = installationRepository.byTool(dependency.toolId).isNotEmpty;
        if (dependencyInstalled) continue;
        final dependencyManifest = manifests.where((m) => m.id == dependency.toolId).toList();
        final dependencyName =
            dependencyManifest.isEmpty ? dependency.toolId : dependencyManifest.first.name;
        findings.add(
          DiagnosticFinding(
            id: 'dependency.missing.${manifest.id}.${dependency.toolId}',
            title: '${manifest.name} needs $dependencyName',
            description: dependency.reason ??
                '${manifest.name} declares $dependencyName as a required dependency, but it was not detected.',
            severity: DiagnosticSeverity.warning,
            category: 'dependency',
            toolId: manifest.id,
            evidence: <String>[
              'required: ${dependency.toolId}'
                  '${dependency.versionConstraint == null ? '' : ' ${dependency.versionConstraint}'}',
            ],
            repairs: <RepairAction>[
              RepairAction(
                kind: RepairKind.installProvider,
                label: 'Open $dependencyName in the installation centre',
                description: 'Shows the providers that can install $dependencyName.',
                payload: <String, Object?>{'toolId': dependency.toolId},
              ),
            ],
          ),
        );
      }
    }
    return findings;
  }

  Future<List<DiagnosticFinding>> _checkPackageManagers() async {
    final findings = <DiagnosticFinding>[];
    final availability = await packageManagerProbe();
    final core = <String>{'winget', 'npm'};
    for (final manager in availability) {
      if (manager.available) continue;
      final severity = core.contains(manager.id)
          ? DiagnosticSeverity.warning
          : DiagnosticSeverity.info;
      findings.add(
        DiagnosticFinding(
          id: 'package_manager.missing.${manager.id}',
          title: '${manager.name} is not available',
          description: manager.reason ??
              '${manager.name} was not found. Install it to enable providers that depend on it.',
          severity: severity,
          category: 'package_manager',
          evidence: <String>[if (manager.reason != null) manager.reason!, 'id: ${manager.id}'],
        ),
      );
    }
    return findings;
  }

  List<DiagnosticFinding> _checkMissingToolchainPrerequisites(List<ToolManifest> manifests) {
    final findings = <DiagnosticFinding>[];
    // Flutter on Windows needs the Windows SDK for desktop builds; without the
    // registry probe we can still tell the user to run flutter doctor.
    final flutterInstalled = installationRepository.byTool('flutter_sdk').isNotEmpty ||
        installationRepository.byTool('flutter').isNotEmpty;
    if (flutterInstalled && Platform.isWindows) {
      findings.add(
        const DiagnosticFinding(
          id: 'sdk.flutter.doctor',
          title: 'Verify the Flutter toolchain',
          description:
              'Flutter desktop builds require Visual Studio C++ tooling and the Windows SDK. '
              'Run "flutter doctor -v" to see exactly which components are missing.',
          severity: DiagnosticSeverity.info,
          category: 'sdk',
          toolId: 'flutter_sdk',
          evidence: <String>['flutter doctor -v'],
          repairs: <RepairAction>[
            RepairAction(
              kind: RepairKind.openDocumentation,
              label: 'Open the Flutter Windows setup guide',
              description: 'Shows the official requirements list.',
              payload: <String, Object?>{'url': 'https://docs.flutter.dev/get-started/install/windows'},
            ),
          ],
        ),
      );
    }
    final androidInstalled = installationRepository.byTool('android_sdk').isNotEmpty;
    if (androidInstalled) {
      final androidHome = Platform.environment['ANDROID_HOME'] ??
          Platform.environment['ANDROID_SDK_ROOT'];
      if (androidHome == null || androidHome.isEmpty) {
        findings.add(
          const DiagnosticFinding(
            id: 'sdk.android.env',
            title: 'ANDROID_HOME is not set',
            description:
                'The Android SDK was detected but ANDROID_HOME/ANDROID_SDK_ROOT is not defined. '
                'Gradle and Flutter expect one of these variables.',
            severity: DiagnosticSeverity.warning,
            category: 'sdk',
            toolId: 'android_sdk',
            evidence: <String>['ANDROID_HOME: (unset)', 'ANDROID_SDK_ROOT: (unset)'],
          ),
        );
      }
    }
    return findings;
  }


  List<DiagnosticFinding> _checkReadOnlyPlatform() {
    if (environment.supportsMutation) return const <DiagnosticFinding>[];
    return <DiagnosticFinding>[
      const DiagnosticFinding(
        id: 'platform.read_only',
        title: 'Environment changes are disabled on this platform',
        description:
            'This build only reads the process environment. Installing, PATH edits and version '
            'activation are available on Windows only.',
        severity: DiagnosticSeverity.info,
        category: 'security',
      ),
    ];
  }

  /// Applies a repair after the UI has obtained explicit confirmation.
  ///
  /// System-scope repairs are rejected here and must go through the elevation
  /// flow.
  Future<RepairOutcome> applyRepair(RepairAction action) async {
    switch (action.kind) {
      case RepairKind.deduplicatePath:
        final scope = EnvironmentScope.fromId(action.payload['scope'] as String?);
        if (scope == EnvironmentScope.system) {
          return const RepairOutcome(
            success: false,
            message: 'System PATH changes require an elevated session.',
          );
        }
        final backupId = await pathManager.deduplicate(scope);
        return RepairOutcome(
          success: true,
          message: backupId == null
              ? 'The PATH already contained no duplicates.'
              : 'Duplicate PATH entries removed. Backup #$backupId was created.',
          backupId: backupId,
        );
      case RepairKind.pruneMissingPathEntries:
        final scope = EnvironmentScope.fromId(action.payload['scope'] as String?);
        if (scope == EnvironmentScope.system) {
          return const RepairOutcome(
            success: false,
            message: 'System PATH changes require an elevated session.',
          );
        }
        final entries = (action.payload['entries'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList();
        final backupId = await pathManager.pruneMissing(scope, missingEntries: entries);
        return RepairOutcome(
          success: true,
          message: backupId == null
              ? 'No PATH entries needed to be removed.'
              : 'Missing PATH entries removed. Backup #$backupId was created.',
          backupId: backupId,
        );
      case RepairKind.addToUserPath:
        final directory = action.payload['directory'] as String?;
        if (directory == null) {
          return const RepairOutcome(success: false, message: 'No directory supplied.');
        }
        final backupId = await pathManager.addDirectory(
          EnvironmentScope.user,
          directory,
          reason: 'Diagnostics repair',
        );
        return RepairOutcome(
          success: true,
          message: 'Directory added to the user PATH.',
          backupId: backupId,
        );
      case RepairKind.redetectTool:
      case RepairKind.installProvider:
      case RepairKind.openDocumentation:
      case RepairKind.reactivateManagedVersion:
        return RepairOutcome(
          success: false,
          message: 'This action is handled by the ${action.kind.label} flow in the UI.',
        );
    }
  }

  /// Whether [value] is a plausible PATH directory inside the DevPilot root.
  static bool isDevPilotManaged(String value) =>
      PathValidator.isInside(value, WindowsLocations.devPilotRoot());
}

/// Result of applying a repair.
class RepairOutcome {
  const RepairOutcome({
    required this.success,
    required this.message,
    this.backupId,
  });

  final bool success;
  final String message;
  final int? backupId;
}
