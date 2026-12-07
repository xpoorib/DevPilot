/// Manifest validation.
///
/// `ToolManifest.fromJson` is intentionally total: it will parse almost
/// anything. This schema layer is the gatekeeper: it rejects unknown provider
/// kinds, operation names, malformed RegExps, non-HTTPS URLs and duplicate ids,
/// and it prunes capabilities that the manifest's providers cannot honour.
///
/// Manifests never carry executable command lines. The only executable fields
/// (`executables`, `versionCommand`, detection `executable`) are validated
/// against the [CommandPolicy] allowlist.
library;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/security/command_policy.dart';

/// Outcome of validating a manifest.
class ManifestValidationResult {
  const ManifestValidationResult({
    required this.manifest,
    required this.warnings,
    required this.errors,
  });

  final ToolManifest? manifest;
  final List<String> warnings;
  final List<String> errors;

  bool get isValid => errors.isEmpty && manifest != null;
}

/// Validates and normalises tool manifests.
class ManifestSchema {
  const ManifestSchema({this.policy = const CommandPolicy()});

  final CommandPolicy policy;

  /// Provider kinds DevPilot implements.
  static const Set<String> providerKinds = <String>{
    'winget',
    'chocolatey',
    'scoop',
    'http_archive',
  };

  /// Detection rule kinds DevPilot implements.
  static const Set<String> detectionKinds = <String>{
    'probe',
    'path_lookup',
    'registry',
  };

  /// Capabilities the application understands.
  static const Set<String> capabilityNames = <String>{
    'detect',
    'version_list',
    'install',
    'uninstall',
    'update',
    'switch_version',
    'verify',
    'project_versions',
    'rollback',
  };

  static final RegExp _idPattern = RegExp(r'^[a-z0-9][a-z0-9_]{0,48}$');

  /// Validates [json] and returns a result containing either a normalised
  /// manifest or a list of hard errors.
  ManifestValidationResult validateMap(Map<String, dynamic> json, {String? source}) {
    final errors = <String>[];
    final warnings = <String>[];
    ToolManifest manifest;
    try {
      manifest = ToolManifest.fromJson(json);
    } on Object catch (error) {
      return ManifestValidationResult(
        manifest: null,
        warnings: warnings,
        errors: <String>['${source ?? 'manifest'}: unreadable document ($error)'],
      );
    }

    if (!_idPattern.hasMatch(manifest.id)) {
      errors.add('Invalid id "${manifest.id}" (expected lower_snake_case).');
    }
    if (manifest.name.trim().isEmpty) {
      errors.add('The name must not be empty.');
    }
    if (manifest.category == null) {
      errors.add('The category is required.');
    }
    if (!_isHttpsUrl(manifest.website) && manifest.website.isNotEmpty) {
      errors.add('The website must be an absolute https:// URL.');
    }
    if (!_isHttpsUrl(manifest.documentation) && manifest.documentation.isNotEmpty) {
      errors.add('The documentation URL must be an absolute https:// URL.');
    }
    if (manifest.platforms.architectures.isEmpty) {
      warnings.add('No target architectures declared; assuming x64.');
    }

    for (final rule in manifest.detection) {
      if (!detectionKinds.contains(rule.kind)) {
        errors.add('Unknown detection kind "${rule.kind}".');
        continue;
      }
      if (rule.kind != 'registry' && rule.executable.trim().isEmpty) {
        errors.add('Detection rule of kind "${rule.kind}" needs an executable.');
      }
      if (rule.kind != 'registry') {
        try {
          policy.validateExecutable(rule.executable);
        } on DevPilotException catch (error) {
          errors.add('Detection executable rejected: ${error.message}');
        }
      }
      if (rule.versionPattern != null && !_isValidRegExp(rule.versionPattern!)) {
        errors.add('Invalid version pattern RegExp for "${rule.executable}".');
      }
      for (final argument in rule.arguments) {
        if (RegExp(r'[;&|`$<>\r\n]').hasMatch(argument)) {
          errors.add('Detection arguments must not contain shell metacharacters.');
        }
      }
    }

    final normalisedProviders = <InstallationProvider>[];
    for (final provider in manifest.providers) {
      if (!providerKinds.contains(provider.kind)) {
        errors.add('Unknown installation provider kind "${provider.kind}".');
        continue;
      }
      switch (provider.kind) {
        case 'http_archive':
          final url = provider.downloadUrlTemplate ?? '';
          if (url.isEmpty) {
            errors.add('Archive provider "${provider.id}" is missing downloadUrlTemplate.');
            continue;
          }
          final sample = url
              .replaceAll('{version}', '1.0.0')
              .replaceAll('{arch}', 'x64')
              .replaceAll('{ext}', 'zip');
          try {
            CommandPolicy.assertTrustedArchiveHost(sample);
          } on DevPilotException catch (error) {
            errors.add('Archive URL rejected: ${error.message}');
          }
          final checksum = provider.checksumUrlTemplate;
          if (checksum == null) {
            warnings.add(
              'Archive provider "${provider.id}" has no checksum source; '
              'installation will require the user to skip verification explicitly.',
            );
          }
          if (provider.archiveKind == null) {
            errors.add('Archive provider "${provider.id}" must declare archiveKind.');
            continue;
          }
          normalisedProviders.add(
            InstallationProvider(
              kind: provider.kind,
              id: provider.id,
              label: provider.label,
              packageManager: null,
              packageId: null,
              requiresElevation: provider.requiresElevation,
              managesDirectoryLayout: true,
              downloadUrlTemplate: provider.downloadUrlTemplate,
              checksumUrlTemplate: provider.checksumUrlTemplate,
              archiveKind: provider.archiveKind,
              extractSubdirectory: provider.extractSubdirectory,
              verificationExecutable: provider.verificationExecutable,
              verificationArguments: provider.verificationArguments,
              verificationVersionPattern: provider.verificationVersionPattern,
            ),
          );
        default:
          if (provider.packageId == null || provider.packageId!.trim().isEmpty) {
            errors.add('Provider "${provider.id}" requires a packageId.');
            continue;
          }
          final manager = provider.packageManager ?? provider.kind;
          if (!policy.allowedExecutables.contains(manager)) {
            errors.add('Package manager "$manager" is not allowed.');
            continue;
          }
          if (provider.downloadUrlTemplate != null ||
              provider.checksumUrlTemplate != null) {
            warnings.add(
              'Provider "${provider.id}" declares download URLs; they are ignored '
              'for package-manager providers.',
            );
          }
          normalisedProviders.add(
            InstallationProvider(
              kind: provider.kind,
              id: provider.id,
              label: provider.label,
              packageManager: manager,
              packageId: provider.packageId,
              requiresElevation: provider.requiresElevation,
              managesDirectoryLayout: false,
              verificationExecutable: provider.verificationExecutable,
              verificationArguments: provider.verificationArguments,
              verificationVersionPattern: provider.verificationVersionPattern,
            ),
          );
      }
    }

    if (manifest.providers.length != normalisedProviders.length) {
      errors.add('One or more providers failed validation.');
    }

    final capabilities = <String>{};
    for (final capability in manifest.capabilities) {
      if (!capabilityNames.contains(capability)) {
        warnings.add('Unknown capability "$capability" was ignored.');
        continue;
      }
      switch (capability) {
        case 'install':
        case 'update':
          if (!normalisedProviders.any((p) => p.isArchive || p.isPackageManager)) {
            warnings.add('Capability "$capability" requires an installation provider.');
            continue;
          }
        case 'uninstall':
        case 'switch_version':
        case 'rollback':
          if (!normalisedProviders.any((p) => p.managesDirectoryLayout)) {
            warnings.add(
              'Capability "$capability" is only available for DevPilot-managed archives.',
            );
            continue;
          }
        case 'version_list':
          if (manifest.providers.isEmpty) {
            warnings.add('Capability "version_list" requires at least one provider.');
            continue;
          }
      }
      capabilities.add(capability);
    }
    // Detection is always available when detection rules exist.
    if (manifest.detection.isNotEmpty) capabilities.add('detect');
    if (manifest.providers.any((p) => p.verificationExecutable != null) ||
        manifest.versionCommand != null) {
      capabilities.add('verify');
    }

    for (final dependency in manifest.dependencies) {
      if (!_idPattern.hasMatch(dependency.toolId)) {
        errors.add('Invalid dependency id "${dependency.toolId}".');
      }
    }

    for (final resource in manifest.resources) {
      if (!_isHttpsUrl(resource.url)) {
        errors.add('Resource "${resource.label}" must use https://');
      }
    }

    if (manifest.versionPattern != null && !_isValidRegExp(manifest.versionPattern!)) {
      errors.add('Invalid top-level versionPattern RegExp.');
    }

    if (errors.isNotEmpty) {
      return ManifestValidationResult(manifest: null, warnings: warnings, errors: errors);
    }

    return ManifestValidationResult(
      manifest: manifest.withCapabilities(capabilities),
      warnings: warnings,
      errors: errors,
    );
  }

  /// Validates a collection, reporting duplicate ids and dependency cycles.
  ManifestBatchResult validateAll(Map<String, Map<String, dynamic>> documents) {
    final valid = <ToolManifest>[];
    final warnings = <String>[];
    final errors = <String>[];
    for (final entry in documents.entries) {
      final result = validateMap(entry.value, source: entry.key);
      if (result.isValid) {
        valid.add(result.manifest!);
      } else {
        errors.addAll(result.errors);
      }
      warnings.addAll(result.warnings.map((w) => '${entry.key}: $w'));
    }

    final seen = <String>{};
    for (final manifest in valid) {
      if (!seen.add(manifest.id)) {
        errors.add('Duplicate tool id "${manifest.id}".');
      }
    }

    final known = valid.map((m) => m.id).toSet();
    for (final manifest in valid) {
      for (final dependency in manifest.dependencies) {
        if (!known.contains(dependency.toolId)) {
          warnings.add(
            '${manifest.id}: dependency "${dependency.toolId}" is not in the catalogue.',
          );
        }
      }
    }

    final cyclic = _findDependencyCycles(valid);
    for (final cycle in cyclic) {
      errors.add('Dependency cycle detected: ${cycle.join(' → ')}.');
    }

    return ManifestBatchResult(
      manifests: valid..sort((a, b) => a.id.compareTo(b.id)),
      warnings: warnings,
      errors: errors,
    );
  }

  List<List<String>> _findDependencyCycles(List<ToolManifest> manifests) {
    final graph = <String, List<String>>{
      for (final manifest in manifests)
        manifest.id: manifest.dependencies.map((d) => d.toolId).toList(),
    };
    final visited = <String>{};
    final stack = <String>[];
    final cycles = <List<String>>[];

    void visit(String node) {
      if (stack.contains(node)) {
        final start = stack.indexOf(node);
        cycles.add(<String>[...stack.sublist(start), node]);
        return;
      }
      if (!visited.add(node)) return;
      stack.add(node);
      for (final child in graph[node] ?? const <String>[]) {
        if (graph.containsKey(child)) visit(child);
      }
      stack.removeLast();
    }

    for (final node in graph.keys) {
      visit(node);
    }
    return cycles;
  }

  bool _isHttpsUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }

  bool _isValidRegExp(String pattern) {
    try {
      RegExp(pattern);
      return true;
    } on FormatException {
      return false;
    }
  }
}

/// Result of validating every bundled manifest.
class ManifestBatchResult {
  const ManifestBatchResult({
    required this.manifests,
    required this.warnings,
    required this.errors,
  });

  final List<ToolManifest> manifests;
  final List<String> warnings;
  final List<String> errors;

  bool get isValid => errors.isEmpty;
}
