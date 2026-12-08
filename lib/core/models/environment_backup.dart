/// Environment variable backup models.
///
/// Backups capture *names* and *values* of the variables DevPilot is about to
/// change. Values are encrypted at rest (see `SecretVault`); this model only
/// carries the plaintext representation between the capture and encryption
/// steps, and never a whole environment snapshot of unrelated secrets.
library;

/// Scope of an environment variable.
enum EnvironmentScope {
  user('user', 'User'),
  system('system', 'System');

  const EnvironmentScope(this.id, this.label);

  final String id;
  final String label;

  static EnvironmentScope fromId(String? id) =>
      id == 'system' ? EnvironmentScope.system : EnvironmentScope.user;
}

/// A snapshot of a single variable before a change.
class EnvironmentBackup {
  const EnvironmentBackup({
    this.id,
    required this.scope,
    required this.createdAt,
    required this.reason,
    required this.variables,
    this.toolId,
    this.restoredAt,
    this.operationId,
  });

  final int? id;
  final EnvironmentScope scope;
  final DateTime createdAt;
  final String reason;

  /// Map of variable name to its previous value. A `null` value means the
  /// variable did not exist before the change.
  final Map<String, String?> variables;

  final String? toolId;
  final DateTime? restoredAt;
  final String? operationId;

  EnvironmentBackup copyWith({int? id, DateTime? restoredAt}) => EnvironmentBackup(
        id: id ?? this.id,
        scope: scope,
        createdAt: createdAt,
        reason: reason,
        variables: variables,
        toolId: toolId,
        restoredAt: restoredAt ?? this.restoredAt,
        operationId: operationId,
      );

  /// Variables that will be created by a restore (did not exist before).
  List<String> get createdVariables => variables.entries
      .where((entry) => entry.value == null)
      .map((entry) => entry.key)
      .toList();

  /// Variables that will be reverted to a previous value.
  List<String> get changedVariables => variables.entries
      .where((entry) => entry.value != null)
      .map((entry) => entry.key)
      .toList();
}

/// A single PATH entry with lightweight metadata for the manager UI.
class PathEntry {
  const PathEntry({
    required this.value,
    required this.index,
    this.normalized,
    this.isDuplicate = false,
    this.exists = false,
    this.isDevPilotManaged = false,
  });

  final String value;
  final int index;
  final String? normalized;
  final bool isDuplicate;
  final bool exists;
  final bool isDevPilotManaged;

  String get display => value.trim();
}

/// A named environment variable with scope and value.
class EnvironmentVariable {
  const EnvironmentVariable({
    required this.name,
    required this.value,
    required this.scope,
  });

  final String name;
  final String value;
  final EnvironmentScope scope;

  bool get hasValue => value.trim().isNotEmpty;
}
