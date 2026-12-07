/// Read-only Windows registry probing used by detection rules.
///
/// Only `reg query` is used (never `reg add`/`reg delete`), and keys come from
/// validated manifests. On non-Windows hosts the probe returns an empty result so
/// detection can continue with PATH probing.
library;

import 'dart:io';

import 'package:devpilot/core/services/process_runner.dart';

/// A parsed `reg query` result for one key.
class RegistryQueryResult {
  const RegistryQueryResult({
    required this.key,
    required this.values,
    required this.subKeys,
    this.error,
  });

  final String key;

  /// Value name (or `(Default)`) to string data.
  final Map<String, String> values;

  /// Immediate sub-key names.
  final List<String> subKeys;

  final String? error;

  String? value(String name) {
    for (final entry in values.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) return entry.value;
    }
    return null;
  }

  String? get defaultOrDisplayName => value('DisplayName');
  String? get displayVersion => value('DisplayVersion');
  String? get installLocation => value('InstallLocation');
}

/// Queries the registry for installed-program metadata.
class RegistryProbe {
  RegistryProbe({required this.processRunner});

  final ProcessRunner processRunner;

  /// Common uninstall keys that hold installed-application metadata.
  static const List<String> uninstallKeys = <String>[
    r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    r'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    r'HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
  ];

  /// Queries a specific key (read-only).
  Future<RegistryQueryResult> query(String key, {bool recursive = false}) async {
    if (!Platform.isWindows) {
      return RegistryQueryResult(
        key: key,
        values: const <String, String>{},
        subKeys: const <String>[],
        error: 'Registry is only available on Windows.',
      );
    }
    final arguments = <String>['query', key];
    if (recursive) arguments.add('/s');
    final result = await processRunner.runRaw(
      ProcessSpec(
        executable: 'reg',
        arguments: arguments,
        timeout: const Duration(seconds: 20),
        skipPolicyValidation: true,
      ),
    );
    if (!result.succeeded) {
      return RegistryQueryResult(
        key: key,
        values: const <String, String>{},
        subKeys: const <String>[],
        error: result.stderr.trim().isEmpty ? 'Registry key not found.' : result.stderr.trim(),
      );
    }
    return parse(key, result.stdout);
  }

  /// Parses `reg query` output.
  static RegistryQueryResult parse(String key, String output) {
    final values = <String, String>{};
    final subKeys = <String>[];
    String? currentKey = key;
    for (final rawLine in output.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trimRight();
      if (line.trim().isEmpty) continue;
      if (line.startsWith('HKEY_')) {
        currentKey = line.trim();
        if (currentKey.toLowerCase() != key.toLowerCase()) {
          subKeys.add(currentKey);
        }
        continue;
      }
      final match = RegExp(r'^\s{2,}(\S.*?)\s{2,}(REG_\w+)\s{2,}(.*)$').firstMatch(line);
      if (match != null) {
        final name = match.group(1)!.trim();
        final data = match.group(3)!.trim();
        values[name] = data;
      }
    }
    return RegistryQueryResult(key: key, values: values, subKeys: subKeys);
  }

  /// Scans uninstall entries for a tool.
  ///
  /// Matching is case-insensitive on [displayNameContains] and supports the
  /// common versioned DisplayName format of vendors (e.g. "Python 3.12.4 (64-bit)").
  Future<List<RegistryQueryResult>> findInstalledPrograms(
    String displayNameContains,
  ) async {
    final matches = <RegistryQueryResult>[];
    if (!Platform.isWindows) return matches;
    final needle = displayNameContains.toLowerCase();
    for (final root in uninstallKeys) {
      final entries = await query(root);
      for (final subKey in entries.subKeys) {
        final details = await query(subKey);
        final displayName = details.value('DisplayName') ?? '';
        if (displayName.toLowerCase().contains(needle)) {
          matches.add(details);
        }
      }
    }
    return matches;
  }
}
