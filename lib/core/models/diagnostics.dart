/// Diagnostics engine models.

/// Severity of a diagnostic finding.
enum DiagnosticSeverity {
  info('info', 'Information'),
  warning('warning', 'Warning'),
  error('error', 'Problem'),
  critical('critical', 'Critical');

  const DiagnosticSeverity(this.id, this.label);

  final String id;
  final String label;

  static DiagnosticSeverity fromId(String? id) {
    for (final value in DiagnosticSeverity.values) {
      if (value.id == id) return value;
    }
    return DiagnosticSeverity.info;
  }
}

/// The kind of repair a finding offers, if any.
enum RepairKind {
  /// Re-apply the version pin recorded for the active DevPilot installation.
  reactivateManagedVersion('reactivate_version', 'Re-activate managed version'),

  /// Add a missing directory to the user PATH (with confirmation).
  addToUserPath('add_to_user_path', 'Add directory to user PATH'),

  /// Remove duplicate PATH entries (with confirmation).
  deduplicatePath('deduplicate_path', 'Remove duplicate PATH entries'),

  /// Remove PATH entries that point to non-existent directories.
  pruneMissingPathEntries('prune_missing_path', 'Remove missing PATH entries'),

  /// Re-run detection for a single tool.
  redetectTool('redetect_tool', 'Re-scan tool'),

  /// Install a recommended provider through the download centre.
  installProvider('install_provider', 'Open in installation centre'),

  /// Open the documentation for manual remediation.
  openDocumentation('open_documentation', 'Open documentation');

  const RepairKind(this.id, this.label);

  final String id;
  final String label;

  static RepairKind? fromId(String? id) {
    for (final value in RepairKind.values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// A concrete, user-confirmable repair attached to a finding.
class RepairAction {
  const RepairAction({
    required this.kind,
    required this.label,
    required this.description,
    this.isDestructive = false,
    this.requiresElevation = false,
    this.payload = const <String, Object?>{},
  });

  final RepairKind kind;
  final String label;
  final String description;

  /// Destructive repairs always show a confirmation dialog with a backup step.
  final bool isDestructive;

  final bool requiresElevation;
  final Map<String, Object?> payload;
}

/// A single diagnostic finding.
class DiagnosticFinding {
  const DiagnosticFinding({
    required this.id,
    required this.title,
    required this.description,
    required this.severity,
    required this.category,
    this.toolId,
    this.evidence = const <String>[],
    this.repairs = const <RepairAction>[],
    this.documentationUrl,
  });

  final String id;
  final String title;
  final String description;
  final DiagnosticSeverity severity;

  /// `path`, `installation`, `version`, `dependency`, `package_manager`,
  /// `sdk`, `security`.
  final String category;

  final String? toolId;

  /// Secret-free evidence strings supporting the finding.
  final List<String> evidence;

  final List<RepairAction> repairs;
  final String? documentationUrl;
}

/// The result of a full diagnostics run.
class DiagnosticsReport {
  const DiagnosticsReport({
    required this.generatedAt,
    required this.findings,
    required this.checksRun,
    this.duration,
  });

  final DateTime generatedAt;
  final List<DiagnosticFinding> findings;
  final int checksRun;
  final Duration? duration;

  int countBySeverity(DiagnosticSeverity severity) =>
      findings.where((f) => f.severity == severity).length;

  bool get isHealthy => findings.every(
        (f) => f.severity == DiagnosticSeverity.info || f.severity == DiagnosticSeverity.warning,
      );

  int get errorCount =>
      countBySeverity(DiagnosticSeverity.error) + countBySeverity(DiagnosticSeverity.critical);

  int get warningCount => countBySeverity(DiagnosticSeverity.warning);

  /// Health score from 0 to 100 used by the dashboard gauge.
  int get healthScore {
    if (checksRun == 0) return 100;
    final penalty = findings.fold<int>(0, (sum, finding) {
      switch (finding.severity) {
        case DiagnosticSeverity.info:
          return sum;
        case DiagnosticSeverity.warning:
          return sum + 4;
        case DiagnosticSeverity.error:
          return sum + 12;
        case DiagnosticSeverity.critical:
          return sum + 25;
      }
    });
    final score = 100 - penalty;
    return score.clamp(0, 100);
  }
}

/// Snapshot of the local development environment for the dashboard.
class SystemSummary {
  const SystemSummary({
    required this.operatingSystem,
    required this.osVersion,
    required this.architecture,
    required this.hostname,
    required this.userName,
    required this.pathEntryCount,
    required this.duplicatePathCount,
    required this.missingPathCount,
    required this.userVariableCount,
    required this.systemVariableCount,
    this.devPilotRoot,
  });

  final String operatingSystem;
  final String osVersion;
  final String architecture;
  final String hostname;
  final String userName;
  final int pathEntryCount;
  final int duplicatePathCount;
  final int missingPathCount;
  final int userVariableCount;
  final int systemVariableCount;
  final String? devPilotRoot;
}
