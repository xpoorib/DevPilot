/// Detects installed tools using manifest rules only.
///
/// Detection is read-only. It probes executables with version arguments declared
/// by the manifest, checks documented path candidates and, on Windows, uninstall
/// registry keys. Every command runs through [ProcessRunner] with a timeout.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/services/process_runner.dart';
import 'package:devpilot/core/services/registry_probe.dart';
import 'package:devpilot/core/utilities/path_utils.dart';

/// One discovered installation.
class DetectedInstallation {
  const DetectedInstallation({
    required this.installation,
    required this.evidence,
  });

  final ToolInstallation installation;

  /// Secret-free explanation of how the installation was found.
  final String evidence;
}

/// Detects tools listed in the catalogue.
class DetectionEngine {
  DetectionEngine({
    required this.processRunner,
    required this.registryProbe,
    this.fileSystem = const FileSystemService(),
    this.environment = const <String, String>{},
  });

  final ProcessRunner processRunner;
  final RegistryProbe registryProbe;
  final FileSystemService fileSystem;

  /// Extra variables (`{ENV}` placeholders resolve against these first).
  final Map<String, String> environment;

  /// Detects every installation of [manifest].
  Future<List<DetectedInstallation>> detect(ToolManifest manifest) async {
    final results = <DetectedInstallation>[];
    final seen = <String>{};

    for (final rule in manifest.detection) {
      switch (rule.kind) {
        case 'probe':
          final detected = await _detectByProbe(manifest, rule);
          _addIfNew(detected, results, seen);
        case 'path_lookup':
          final detected = await _detectByPathLookup(manifest, rule);
          _addIfNew(detected, results, seen);
        case 'registry':
          final detected = await _detectByRegistry(manifest, rule);
          _addIfNew(detected, results, seen);
      }
    }
    return results;
  }

  void _addIfNew(
    DetectedInstallation? candidate,
    List<DetectedInstallation> results,
    Set<String> seen,
  ) {
    if (candidate == null) return;
    if (seen.add(candidate.installation.identityKey)) {
      results.add(candidate);
    }
  }

  Future<DetectedInstallation?> _detectByProbe(ToolManifest manifest, DetectionRule rule) async {
    final resolved = await _resolveExecutable(rule.executable);
    if (resolved == null) return null;
    final pattern = rule.versionPattern ?? manifest.versionPattern;
    final arguments = rule.arguments.isNotEmpty
        ? rule.arguments
        : (manifest.versionCommand ?? const <String>['--version']);
    final result = await _safeRun(resolved, arguments);
    if (result == null) return null;
    final version = _extractVersion('${result.stdout}\n${result.stderr}', pattern);
    if (version == null) return null;
    return DetectedInstallation(
      installation: ToolInstallation(
        toolId: manifest.id,
        version: version,
        installPath: _guessInstallRoot(resolved, version),
        executablePath: resolved,
        detectedAt: DateTime.now(),
        source: InstallationSource.detected,
        extra: <String, Object?>{
          'detection': 'probe',
          'command': '$resolved ${arguments.join(' ')}',
        },
      ),
      evidence: 'probe: $resolved ${arguments.join(' ')} → $version',
    );
  }

  Future<DetectedInstallation?> _detectByPathLookup(
    ToolManifest manifest,
    DetectionRule rule,
  ) async {
    final roots = <String>[];
    for (final candidate in rule.pathCandidates) {
      roots.add(_expandEnvironment(candidate));
    }
    final names = <String>[
      if (rule.executable.isNotEmpty) rule.executable,
      ...manifest.executables,
    ];
    for (final root in roots) {
      if (!fileSystem.directoryExists(root)) continue;
      for (final name in names) {
        for (final versionDir in _versionDirectories(root)) {
          final candidate = p.join(root, versionDir, _executableFileName(name, root: p.join(root, versionDir)));
          if (!fileSystem.exists(candidate)) continue;
          final result = await _safeRun(
            candidate,
            manifest.versionCommand ?? const <String>['--version'],
          );
          final version = _extractVersion(
            '${result?.stdout ?? ''}\n${result?.stderr ?? ''}',
            manifest.versionPattern,
          ) ??
              versionDir;
          return DetectedInstallation(
            installation: ToolInstallation(
              toolId: manifest.id,
              version: version,
              installPath: p.join(root, versionDir),
              executablePath: candidate,
              detectedAt: DateTime.now(),
              source: InstallationSource.detected,
              extra: <String, Object?>{'detection': 'path_lookup', 'root': root},
            ),
            evidence: 'path_lookup: $candidate → $version',
          );
        }
      }
    }
    return null;
  }

  Future<DetectedInstallation?> _detectByRegistry(
    ToolManifest manifest,
    DetectionRule rule,
  ) async {
    if (!Platform.isWindows) return null;
    final needles = rule.pathCandidates.isNotEmpty
        ? rule.pathCandidates
        : <String>[manifest.name];
    for (final needle in needles) {
      final entries = await registryProbe.findInstalledPrograms(needle);
      for (final entry in entries) {
        final version = entry.displayVersion;
        if (version == null || version.trim().isEmpty) continue;
        final location = entry.installLocation;
        return DetectedInstallation(
          installation: ToolInstallation(
            toolId: manifest.id,
            version: version.trim(),
            installPath: (location == null || location.isEmpty) ? null : location,
            executablePath: _firstExecutableIn(location, manifest.executables),
            detectedAt: DateTime.now(),
            source: InstallationSource.detected,
            extra: <String, Object?>{'detection': 'registry', 'key': entry.key},
          ),
          evidence: 'registry: ${entry.key} → $version',
        );
      }
    }
    return null;
  }

  Future<String?> _resolveExecutable(String executable) async {
    if (executable.isEmpty) return null;
    if (p.isAbsolute(executable)) {
      return fileSystem.exists(executable) ? executable : null;
    }
    for (final name in <String>[
      executable,
      executable.endsWith('.exe') ? executable : '$executable.exe',
      executable.endsWith('.cmd') ? executable : '$executable.cmd',
      executable.endsWith('.bat') ? executable : '$executable.bat',
    ]) {
      final resolved = await processRunner.which(name);
      if (resolved != null) return resolved;
    }
    return null;
  }

  Future<ProcessResultData?> _safeRun(String executable, List<String> arguments) async {
    for (final args in <List<String>>[
      if (arguments.isNotEmpty) arguments,
      if (arguments.isEmpty) const <String>['--version'],
    ]) {
      try {
        final result = await processRunner.run(
          ProcessSpec(
            executable: executable,
            arguments: args,
            timeout: const Duration(seconds: 12),
          ),
        );
        if (result.stdout.trim().isEmpty && result.stderr.trim().isEmpty) continue;
        if (result.timedOut) continue;
        return result;
      } on Object {
        continue;
      }
    }
    return null;
  }

  String? _extractVersion(String output, String? pattern) {
    if (output.trim().isEmpty) return null;
    if (pattern != null) {
      final match = RegExp(pattern, multiLine: true).firstMatch(output);
      if (match != null) {
        final group = match.groupCount >= 2 ? match.group(2) ?? match.group(1) : match.group(1);
        final value = (group ?? match.group(0))?.trim();
        if (value != null && value.isNotEmpty) return value;
      }
    }
    // Fallback: first semantic-looking token.
    final fallback = RegExp(r'\b(v?\d+\.\d+(?:\.\d+)?(?:[-+][0-9A-Za-z.]+)?)\b')
        .firstMatch(output);
    return fallback?.group(1)?.replaceFirst(RegExp(r'^v'), '');
  }

  String _expandEnvironment(String template) {
    var value = template;
    for (final entry in <String, String>{...Platform.environment, ...environment}.entries) {
      value = value.replaceAll('{\${${entry.key}}}', entry.value);
      value = value.replaceAll('{${entry.key}}', entry.value);
      value = value.replaceAll('%${entry.key}%', entry.value);
    }
    return value;
  }

  String? _guessInstallRoot(String executable, String version) {
    var parent = p.dirname(executable);
    // Walk up to three levels to find a directory that embeds the version.
    for (var i = 0; i < 3; i++) {
      if (p.basename(parent).contains(version)) return parent;
      final next = p.dirname(parent);
      if (next == parent) break;
      parent = next;
    }
    return p.dirname(executable);
  }

  List<String> _versionDirectories(String root) {
    final dirs = fileSystem.listDirectories(root);
    final versioned = dirs.where((d) => RegExp(r'\d+\.\d+').hasMatch(d)).toList()
      ..sort();
    return versioned.reversed.toList(growable: false);
  }

  String _executableFileName(String name, {required String root}) {
    if (Platform.isWindows) {
      final withExtension = name.endsWith('.exe') ? name : '$name.exe';
      final binCandidate = p.join(root, 'bin', withExtension);
      return File(binCandidate).existsSync() ? withExtension : withExtension;
    }
    return name;
  }

  String? _firstExecutableIn(String? directory, List<String> executables) {
    if (directory == null || directory.isEmpty) return null;
    for (final name in executables) {
      final candidate = p.join(
        directory,
        'bin',
        Platform.isWindows && !name.endsWith('.exe') ? '$name.exe' : name,
      );
      if (fileSystem.exists(candidate)) return candidate;
      final direct = p.join(directory, name);
      if (fileSystem.exists(direct)) return direct;
    }
    return null;
  }
}
