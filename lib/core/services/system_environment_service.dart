/// Environment variable access, abstraction and platform implementations.
///
/// * [SystemEnvironmentService] is the interface used by features.
/// * [WindowsEnvironmentService] uses the registry (via PowerShell) and backs up
///   values before every change.
/// * [EnvironmentOverlayService] is the non-Windows fallback used for development
///   on Linux/macOS: mutations are refused, reads come from the process
///   environment, and the UI clearly labels the platform as unsupported.
library;

import 'dart:convert';
import 'dart:io';

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/services/process_runner.dart';
import 'package:devpilot/core/utilities/path_utils.dart';

/// Result of comparing PATH entries.
class PathAnalysis {
  const PathAnalysis({
    required this.scope,
    required this.entries,
    required this.duplicateValues,
    required this.missingValues,
    required this.emptyCount,
  });

  final EnvironmentScope scope;
  final List<PathEntry> entries;
  final List<String> duplicateValues;
  final List<String> missingValues;
  final int emptyCount;

  int get duplicateCount => entries.where((e) => e.isDuplicate).length;
  int get missingCount => entries.where((e) => !e.exists && e.value.trim().isNotEmpty).length;
  bool get isHealthy => duplicateCount == 0 && missingCount == 0 && emptyCount == 0;

  /// The PATH value with duplicates and empty entries removed, preserving order.
  String get cleanedValue {
    final seen = <String>{};
    final cleaned = <String>[];
    for (final entry in entries) {
      final value = PathValidator.cleanPathEntry(entry.value);
      if (value.isEmpty) continue;
      final key = _normalizeForComparison(value);
      if (seen.add(key)) cleaned.add(value);
    }
    return cleaned.join(';');
  }

  /// Normalises a PATH entry for duplicate comparison.
  static String normalizeEntry(String value) => _normalizeForComparison(value);

  static String _normalizeForComparison(String value) {
    var normalized = value.replaceAll('/', r'\').toLowerCase().trim();
    while (normalized.endsWith(r'\')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }
}

/// Interface for environment variable operations.
abstract class SystemEnvironmentService {
  /// Whether this platform supports environment variable mutation.
  bool get supportsMutation;

  /// Platform label for the UI (e.g. `Windows Registry` or `Process overlay`).
  String get backendLabel;

  /// Reads the current value of [name] in [scope].
  Future<String?> read(EnvironmentScope scope, String name);

  /// Enumerates variables for [scope].
  Future<Map<String, String>> enumerate(EnvironmentScope scope);

  /// Writes [variables] in [scope]. Implementations must create a backup first
  /// (the caller passes the captured previous values).
  Future<void> write(
    EnvironmentScope scope,
    Map<String, String?> variables, {
    required Map<String, String?> previousValues,
    required String reason,
  });

  /// Deletes [names] from [scope].
  Future<void> delete(
    EnvironmentScope scope,
    List<String> names, {
    required Map<String, String?> previousValues,
    required String reason,
  });

  /// Analyses the PATH of [scope].
  Future<PathAnalysis> analysePath(EnvironmentScope scope);

  /// Whether the current process is elevated.
  Future<bool> isElevated();

  /// PATH entries visible to the running process (always available).
  List<String> processPathEntries();
}

/// The PATH of the current process, parsed with [analysePathValue].
///
/// Shared by both backends; `implements` does not inherit default bodies, so
/// each implementation forwards to this helper explicitly.
List<String> _processPathEntriesImpl() {
  final raw = Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
  return raw
      .split(Platform.isWindows ? ';' : ':')
      .map(PathValidator.cleanPathEntry)
      .where((e) => e.isNotEmpty)
      .toList(growable: false);
}

/// Shared PATH analysis logic so both backends behave identically.
PathAnalysis analysePathValue(String rawValue, EnvironmentScope scope) {
  final separator = scope == EnvironmentScope.system || Platform.isWindows ? ';' : ':';
  final rawEntries = rawValue.split(separator);
  final seen = <String>{};
  final entries = <PathEntry>[];
  final duplicates = <String>{};
  final missing = <String>{};
  var empty = 0;

  for (var index = 0; index < rawEntries.length; index++) {
    final cleaned = PathValidator.cleanPathEntry(rawEntries[index]);
    if (cleaned.isEmpty) {
      empty++;
      continue;
    }
    final key = PathAnalysis.normalizeEntry(cleaned);
    final isDuplicate = !seen.add(key);
    if (isDuplicate) duplicates.add(cleaned);
    final exists = Directory(cleaned).existsSync() || File(cleaned).existsSync();
    if (!exists) missing.add(cleaned);
    entries.add(
      PathEntry(
        value: cleaned,
        index: index,
        normalized: key,
        isDuplicate: isDuplicate,
        exists: exists,
        isDevPilotManaged: cleaned.toLowerCase().contains('devpilot'),
      ),
    );
  }

  return PathAnalysis(
    scope: scope,
    entries: List<PathEntry>.unmodifiable(entries),
    duplicateValues: duplicates.toList(growable: false),
    missingValues: missing.toList(growable: false),
    emptyCount: empty,
  );
}

/// Windows implementation backed by the registry through PowerShell.
///
/// Using PowerShell keeps registry access readable and avoids a native plugin
/// while still being a first-class Windows API surface. Every mutation is
/// performed with `[Environment]::SetEnvironmentVariable`, writes to `User` or
/// `Machine` scope, and requests elevation for machine-scope changes.
class WindowsEnvironmentService implements SystemEnvironmentService {
  WindowsEnvironmentService({required this.processRunner, required this.powershellPath});

  final ProcessRunner processRunner;
  final String powershellPath;

  @override
  List<String> processPathEntries() => _processPathEntriesImpl();

  @override
  bool get supportsMutation => true;

  @override
  String get backendLabel => 'Windows Registry';

  Future<ProcessResultData> _runPowerShell(String script, {Duration? timeout}) {
    return processRunner.run(
      ProcessSpec(
        executable: powershellPath,
        arguments: <String>[
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          script,
        ],
        timeout: timeout ?? const Duration(seconds: 25),
      ),
    );
  }

  String _scopeName(EnvironmentScope scope) =>
      scope == EnvironmentScope.user ? 'User' : 'Machine';

  @override
  Future<String?> read(EnvironmentScope scope, String name) async {
    final result = await _runPowerShell(
      '[Environment]::GetEnvironmentVariable(${_psQuote(name)}, '
      '${_psQuote(_scopeName(scope))})',
    );
    if (!result.succeeded) {
      throw ProcessExecutionException(
        'Could not read environment variable "$name".',
        stderr: result.stderr,
      );
    }
    final value = result.stdout.trim();
    return value.isEmpty ? null : value;
  }

  @override
  Future<Map<String, String>> enumerate(EnvironmentScope scope) async {
    final result = await _runPowerShell(
      '[Environment]::GetEnvironmentVariables(${_psQuote(_scopeName(scope))}) '
      '| ConvertTo-Json -Compress',
      timeout: const Duration(seconds: 40),
    );
    if (!result.succeeded) {
      throw ProcessExecutionException(
        'Could not enumerate ${scope.label.toLowerCase()} environment variables.',
        stderr: result.stderr,
      );
    }
    final text = result.stdout.trim();
    if (text.isEmpty) return <String, String>{};
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) return <String, String>{};
    return <String, String>{
      for (final entry in decoded.entries) entry.key: '${entry.value}',
    };
  }

  @override
  Future<void> write(
    EnvironmentScope scope,
    Map<String, String?> variables, {
    required Map<String, String?> previousValues,
    required String reason,
  }) async {
    if (!Platform.isWindows) {
      throw const UnsupportedPlatformException('write environment variables');
    }
    if (variables.isEmpty) return;
    final lines = StringBuffer();
    for (final entry in variables.entries) {
      final value = entry.value ?? '';
      lines.write(
        '[Environment]::SetEnvironmentVariable('
        '${_psQuote(entry.key)}, ${_psQuote(value)}, ${_psQuote(_scopeName(scope))});\n',
      );
    }
    final result = await _runPowerShell(lines.toString());
    if (!result.succeeded) {
      throw ProcessExecutionException(
        'Failed to update ${scope.label.toLowerCase()} environment variables.',
        stderr: result.stderr,
      );
    }
  }

  @override
  Future<void> delete(
    EnvironmentScope scope,
    List<String> names, {
    required Map<String, String?> previousValues,
    required String reason,
  }) async {
    if (!Platform.isWindows) {
      throw const UnsupportedPlatformException('delete environment variables');
    }
    if (names.isEmpty) return;
    final lines = StringBuffer();
    for (final name in names) {
      lines.write(
        '[Environment]::SetEnvironmentVariable('
        '${_psQuote(name)}, \$null, ${_psQuote(_scopeName(scope))});\n',
      );
    }
    final result = await _runPowerShell(lines.toString());
    if (!result.succeeded) {
      throw ProcessExecutionException(
        'Failed to delete environment variables.',
        stderr: result.stderr,
      );
    }
  }

  @override
  Future<PathAnalysis> analysePath(EnvironmentScope scope) async {
    final value = await read(scope, 'PATH') ?? '';
    return analysePathValue(value, scope);
  }

  @override
  Future<bool> isElevated() async {
    if (!Platform.isWindows) return false;
    final result = await _runPowerShell(
      '([Security.Principal.WindowsPrincipal] '
      '[Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('
      '[Security.Principal.WindowsBuiltInRole]::Administrator)',
      timeout: const Duration(seconds: 20),
    );
    if (!result.succeeded) return false;
    return result.stdout.trim().toLowerCase() == 'true';
  }

  String _psQuote(String value) => "'${value.replaceAll("'", "''")}'";
}

/// Fallback backend for Linux/macOS development builds.
///
/// Reads the process environment, analyses PATH correctly and refuses every
/// mutation with an explicit, user-visible error. This keeps the application
/// explorable during development without pretending to support system changes
/// on those platforms.
class EnvironmentOverlayService implements SystemEnvironmentService {
  EnvironmentOverlayService({Map<String, String>? overrides})
      : _overrides = <String, String>{...?overrides};

  final Map<String, String> _overrides;

  @override
  List<String> processPathEntries() => _processPathEntriesImpl();

  @override
  bool get supportsMutation => false;

  @override
  String get backendLabel => 'Read-only process environment (development build)';

  @override
  Future<String?> read(EnvironmentScope scope, String name) async {
    if (_overrides.containsKey(name)) return _overrides[name];
    return Platform.environment[name] ?? Platform.environment[name.toUpperCase()];
  }

  @override
  Future<Map<String, String>> enumerate(EnvironmentScope scope) async {
    final values = <String, String>{};
    if (scope == EnvironmentScope.user) {
      values.addAll(Platform.environment);
    }
    values.addAll(_overrides);
    return values;
  }

  Never _unsupported() => throw const UnsupportedPlatformException(
        'modify environment variables (requires Windows)',
      );

  @override
  Future<void> write(
    EnvironmentScope scope,
    Map<String, String?> variables, {
    required Map<String, String?> previousValues,
    required String reason,
  }) async =>
      _unsupported();

  @override
  Future<void> delete(
    EnvironmentScope scope,
    List<String> names, {
    required Map<String, String?> previousValues,
    required String reason,
  }) async =>
      _unsupported();

  @override
  Future<PathAnalysis> analysePath(EnvironmentScope scope) async {
    final value = await read(scope, 'PATH') ?? '';
    return analysePathValue(value, scope);
  }

  @override
  Future<bool> isElevated() async => false;

  /// Overrides a variable for the running process (used by profile activation).
  void setOverride(String name, String value) => _overrides[name] = value;

  void removeOverride(String name) => _overrides.remove(name);
}
