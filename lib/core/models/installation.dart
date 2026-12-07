/// Persistence models for detected and managed tool installations.

import 'tool_category.dart';

/// Where an installation record came from.
enum InstallationSource {
  /// Found by probing the system (PATH, registry, well-known folders).
  detected('detected', 'Detected'),

  /// Installed by DevPilot into its managed directory.
  managed('managed', 'Managed by DevPilot'),

  /// A package manager reported it (winget/choco/...).
  packageManager('package_manager', 'Package manager'),

  /// Added manually by the user with an explicit executable path.
  manual('manual', 'Added manually');

  const InstallationSource(this.id, this.label);

  final String id;
  final String label;

  static InstallationSource fromId(String? id) {
    for (final value in InstallationSource.values) {
      if (value.id == id) return value;
    }
    return InstallationSource.detected;
  }
}

/// A single installed version of a tool on this machine.
class ToolInstallation {
  const ToolInstallation({
    this.id,
    required this.toolId,
    required this.version,
    this.installPath,
    this.executablePath,
    this.source = InstallationSource.detected,
    this.isActive = false,
    this.managedByDevPilot = false,
    this.providerId,
    this.verifiedAt,
    required this.detectedAt,
    this.architecture,
    this.extra,
  });

  /// Database primary key (`null` for unsaved records).
  final int? id;

  /// Manifest tool id, e.g. `python`.
  final String toolId;

  /// Version string exactly as detected.
  final String version;

  /// Installation root directory, when known.
  final String? installPath;

  /// Absolute path of the main executable, when known.
  final String? executablePath;

  final InstallationSource source;

  /// Whether this record is the active version for [toolId].
  final bool isActive;

  /// Whether DevPilot created this installation.
  final bool managedByDevPilot;

  /// Provider id that produced the installation (`null` for detected ones).
  final String? providerId;

  final DateTime? verifiedAt;
  final DateTime detectedAt;
  final String? architecture;

  /// Additional JSON metadata (package id, registry key, ...).
  final Map<String, Object?>? extra;

  ToolInstallation copyWith({
    int? id,
    String? toolId,
    String? version,
    String? installPath,
    String? executablePath,
    InstallationSource? source,
    bool? isActive,
    bool? managedByDevPilot,
    String? providerId,
    DateTime? verifiedAt,
    DateTime? detectedAt,
    String? architecture,
    Map<String, Object?>? extra,
  }) {
    return ToolInstallation(
      id: id ?? this.id,
      toolId: toolId ?? this.toolId,
      version: version ?? this.version,
      installPath: installPath ?? this.installPath,
      executablePath: executablePath ?? this.executablePath,
      source: source ?? this.source,
      isActive: isActive ?? this.isActive,
      managedByDevPilot: managedByDevPilot ?? this.managedByDevPilot,
      providerId: providerId ?? this.providerId,
      verifiedAt: verifiedAt ?? this.verifiedAt,
      detectedAt: detectedAt ?? this.detectedAt,
      architecture: architecture ?? this.architecture,
      extra: extra ?? this.extra,
    );
  }

  /// Whether the installation can be safely removed by DevPilot.
  bool get isRemovable => managedByDevPilot && (installPath?.isNotEmpty ?? false);

  /// A stable deduplication key.
  String get identityKey =>
      '$toolId|$version|${(installPath ?? '').toLowerCase()}|${(executablePath ?? '').toLowerCase()}';
}

/// Status of an installation history entry.
enum OperationStatus {
  pending('pending', 'Pending'),
  running('running', 'Running'),
  succeeded('succeeded', 'Succeeded'),
  failed('failed', 'Failed'),
  cancelled('cancelled', 'Cancelled'),
  rolledBack('rolled_back', 'Rolled back');

  const OperationStatus(this.id, this.label);

  final String id;
  final String label;

  static OperationStatus fromId(String? id) {
    for (final value in OperationStatus.values) {
      if (value.id == id) return value;
    }
    return OperationStatus.pending;
  }

  bool get isTerminal =>
      this == OperationStatus.succeeded ||
      this == OperationStatus.failed ||
      this == OperationStatus.cancelled ||
      this == OperationStatus.rolledBack;
}

/// Kinds of operation recorded in installation history.
enum OperationKind {
  install('install', 'Install'),
  uninstall('uninstall', 'Uninstall'),
  update('update', 'Update'),
  switchVersion('switch_version', 'Switch version'),
  verify('verify', 'Verify'),
  detect('detect', 'Detection scan'),
  profileActivate('profile_activate', 'Activate profile'),
  envChange('env_change', 'Environment change'),
  download('download', 'Download'),
  rollback('rollback', 'Rollback');

  const OperationKind(this.id, this.label);

  final String id;
  final String label;

  static OperationKind fromId(String? id) {
    for (final value in OperationKind.values) {
      if (value.id == id) return value;
    }
    return OperationKind.detect;
  }
}

/// A historical record of a mutating (or meaningful) operation.
class InstallationHistoryEntry {
  const InstallationHistoryEntry({
    this.id,
    required this.toolId,
    this.toolName,
    required this.kind,
    required this.status,
    required this.startedAt,
    this.finishedAt,
    this.summary,
    this.logPath,
    this.fromVersion,
    this.toVersion,
    this.providerId,
    this.errorMessage,
    this.metadata,
  });

  final int? id;
  final String toolId;
  final String? toolName;
  final OperationKind kind;
  final OperationStatus status;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final String? summary;
  final String? logPath;
  final String? fromVersion;
  final String? toVersion;
  final String? providerId;
  final String? errorMessage;
  final Map<String, Object?>? metadata;

  Duration? get duration =>
      finishedAt == null ? null : finishedAt!.difference(startedAt);

  ToolInstallation toInstallationStub() => ToolInstallation(
        toolId: toolId,
        version: toVersion ?? fromVersion ?? '',
        detectedAt: startedAt,
      );
}

/// A software catalogue entry combined with local status, ready for the UI.
class ToolOverview {
  const ToolOverview({
    required this.toolId,
    required this.name,
    required this.category,
    required this.description,
    required this.isDetected,
    required this.installations,
    this.activeVersion,
    this.latestKnownVersion,
    this.updateAvailable = false,
    this.isSupportedOnPlatform = true,
    this.notes,
  });

  final String toolId;
  final String name;
  final ToolCategory category;
  final String description;
  final bool isDetected;
  final List<ToolInstallation> installations;
  final String? activeVersion;

  /// Highest version DevPilot can see locally or through a provider catalogue.
  final String? latestKnownVersion;

  final bool updateAvailable;
  final bool isSupportedOnPlatform;
  final String? notes;

  int get installationCount => installations.length;
  bool get hasMultipleVersions => installations.length > 1;
  String? get primaryInstallPath =>
      installations.isEmpty ? null : installations.first.installPath;
}
