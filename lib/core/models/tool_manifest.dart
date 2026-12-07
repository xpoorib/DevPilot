/// Immutable, validated tool manifest model.
///
/// Manifests are data, never code. They describe *how* to detect, install and
/// verify a tool, but the application decides *what* is safe to execute using a
/// fixed catalogue of provider kinds and operation kinds defined in
/// `manifest_schema.dart`.
library;

import 'tool_category.dart';

/// A single detection rule: how to discover an installed version of a tool.
class DetectionRule {
  const DetectionRule({
    required this.kind,
    required this.executable,
    this.arguments = const <String>[],
    this.versionPattern,
    this.pathCandidates = const <String>[],
    this.registryPaths = const <String>[],
  });

  /// One of `probe`, `path_lookup`, `registry`.
  final String kind;

  /// Executable name or absolute path (probe/path_lookup only).
  final String executable;

  /// Arguments passed verbatim (never shell-interpreted).
  final List<String> arguments;

  /// RegExp matched against combined stdout/stderr to extract a version.
  final String? versionPattern;

  /// Candidate absolute paths, supporting `${ENV}` expansion.
  final List<String> pathCandidates;

  /// Registry keys, used only by the Windows registry detector.
  final List<String> registryPaths;

  factory DetectionRule.fromJson(Map<String, dynamic> json) {
    return DetectionRule(
      kind: json['kind'] as String,
      executable: json['executable'] as String? ?? '',
      arguments: _stringList(json['arguments']),
      versionPattern: json['versionPattern'] as String?,
      pathCandidates: _stringList(json['pathCandidates']),
      registryPaths: _stringList(json['registryPaths']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': kind,
        'executable': executable,
        if (arguments.isNotEmpty) 'arguments': arguments,
        if (versionPattern != null) 'versionPattern': versionPattern,
        if (pathCandidates.isNotEmpty) 'pathCandidates': pathCandidates,
        if (registryPaths.isNotEmpty) 'registryPaths': registryPaths,
      };
}

/// How DevPilot can install a specific tool version on Windows.
class InstallationProvider {
  const InstallationProvider({
    required this.kind,
    required this.id,
    required this.label,
    required this.packageManager,
    required this.packageId,
    this.requiresElevation = false,
    this.managesDirectoryLayout = false,
    this.downloadUrlTemplate,
    this.checksumUrlTemplate,
    this.archiveKind,
    this.extractSubdirectory,
    this.verificationExecutable,
    this.verificationArguments = const <String>[],
    this.verificationVersionPattern,
  });

  /// `winget`, `chocolatey`, `scoop` or `http_archive`.
  final String kind;

  /// Stable identifier referenced by installation jobs.
  final String id;

  /// Human readable provider label.
  final String label;

  /// Package manager executable name for PM providers (`null` for archives).
  final String? packageManager;

  /// Package identifier understood by the manager, e.g. `Python.Python.3.12`.
  final String? packageId;

  /// Whether the provider needs an elevated shell.
  final bool requiresElevation;

  /// Whether the provider installs into a versioned, DevPilot-managed folder.
  final bool managesDirectoryLayout;

  /// Archive URL template. Supports `{version}`, `{arch}` and `{ext}`.
  final String? downloadUrlTemplate;

  /// Checksum URL template, e.g. a `.sha256` sidecar file.
  final String? checksumUrlTemplate;

  /// `zip`, `tar.gz` or `7z`.
  final String? archiveKind;

  /// Directory inside the archive that becomes the installation root.
  final String? extractSubdirectory;

  /// Executable (relative to the installation root) used to verify success.
  final String? verificationExecutable;

  /// Arguments used to print the version for verification.
  final List<String> verificationArguments;

  /// RegExp used to extract a version from the verification output.
  final String? verificationVersionPattern;

  factory InstallationProvider.fromJson(Map<String, dynamic> json) {
    return InstallationProvider(
      kind: json['kind'] as String,
      id: json['id'] as String,
      label: json['label'] as String? ?? json['kind'] as String,
      packageManager: json['packageManager'] as String?,
      packageId: json['packageId'] as String?,
      requiresElevation: json['requiresElevation'] as bool? ?? false,
      managesDirectoryLayout: json['managesDirectoryLayout'] as bool? ?? false,
      downloadUrlTemplate: json['downloadUrlTemplate'] as String?,
      checksumUrlTemplate: json['checksumUrlTemplate'] as String?,
      archiveKind: json['archiveKind'] as String?,
      extractSubdirectory: json['extractSubdirectory'] as String?,
      verificationExecutable: json['verificationExecutable'] as String?,
      verificationArguments: _stringList(json['verificationArguments']),
      verificationVersionPattern: json['verificationVersionPattern'] as String?,
    );
  }

  bool get isArchive => kind == 'http_archive';
  bool get isPackageManager => !isArchive;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': kind,
        'id': id,
        'label': label,
        if (packageManager != null) 'packageManager': packageManager,
        if (packageId != null) 'packageId': packageId,
        'requiresElevation': requiresElevation,
        'managesDirectoryLayout': managesDirectoryLayout,
        if (downloadUrlTemplate != null) 'downloadUrlTemplate': downloadUrlTemplate,
        if (checksumUrlTemplate != null) 'checksumUrlTemplate': checksumUrlTemplate,
        if (archiveKind != null) 'archiveKind': archiveKind,
        if (extractSubdirectory != null) 'extractSubdirectory': extractSubdirectory,
        if (verificationExecutable != null)
          'verificationExecutable': verificationExecutable,
        if (verificationArguments.isNotEmpty)
          'verificationArguments': verificationArguments,
        if (verificationVersionPattern != null)
          'verificationVersionPattern': verificationVersionPattern,
      };
}

/// An external link shown to the user (documentation, downloads, source).
class ResourceLink {
  const ResourceLink({required this.label, required this.url});

  final String label;
  final String url;

  factory ResourceLink.fromJson(Map<String, dynamic> json) => ResourceLink(
        label: json['label'] as String,
        url: json['url'] as String,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{'label': label, 'url': url};
}

/// A dependency on another tool in the catalogue.
class ToolDependency {
  const ToolDependency({
    required this.toolId,
    this.versionConstraint,
    this.optional = false,
    this.reason,
  });

  final String toolId;
  final String? versionConstraint;
  final bool optional;
  final String? reason;

  factory ToolDependency.fromJson(Map<String, dynamic> json) => ToolDependency(
        toolId: json['toolId'] as String,
        versionConstraint: json['versionConstraint'] as String?,
        optional: json['optional'] as bool? ?? false,
        reason: json['reason'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'toolId': toolId,
        if (versionConstraint != null) 'versionConstraint': versionConstraint,
        'optional': optional,
        if (reason != null) 'reason': reason,
      };
}

/// Whether a tool is available on Windows x64.
class PlatformSupport {
  const PlatformSupport({
    this.windows = true,
    this.linux = false,
    this.macos = false,
    this.architectures = const <String>['x64'],
  });

  final bool windows;
  final bool linux;
  final bool macos;
  final List<String> architectures;

  factory PlatformSupport.fromJson(Map<String, dynamic> json) => PlatformSupport(
        windows: json['windows'] as bool? ?? true,
        linux: json['linux'] as bool? ?? false,
        macos: json['macos'] as bool? ?? false,
        architectures: _stringList(json['architectures']).isEmpty
            ? const <String>['x64']
            : _stringList(json['architectures']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'windows': windows,
        'linux': linux,
        'macos': macos,
        'architectures': architectures,
      };
}

/// A complete, validated tool manifest.
class ToolManifest {
  const ToolManifest({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.website,
    required this.documentation,
    required this.platforms,
    required this.detection,
    required this.providers,
    required this.capabilities,
    this.executables = const <String>[],
    this.versionCommand,
    this.versionPattern,
    this.requiresElevation = false,
    this.dependencies = const <ToolDependency>[],
    this.resources = const <ResourceLink>[],
    this.tags = const <String>[],
    this.manifestVersion = 1,
    this.license,
    this.notes,
  });

  /// Stable, lower-case identifier, e.g. `python`.
  final String id;

  /// Display name, e.g. `Python`.
  final String name;

  final ToolCategory category;
  final String description;

  /// Official project website (validated to be https).
  final String website;

  /// Official documentation URL (validated to be https).
  final String documentation;

  final PlatformSupport platforms;

  /// Detection rules, evaluated in order until one succeeds.
  final List<DetectionRule> detection;

  /// Supported installation providers on this platform.
  final List<InstallationProvider> providers;

  /// Operations the tool genuinely supports in this build.
  final Set<String> capabilities;

  /// Executable base names used for detection and version probing.
  final List<String> executables;

  /// Arguments that make the executable print its version.
  final List<String>? versionCommand;

  /// RegExp that extracts a version from `--version` output.
  final String? versionPattern;

  /// Whether installing/updating needs elevation.
  final bool requiresElevation;

  final List<ToolDependency> dependencies;
  final List<ResourceLink> resources;
  final List<String> tags;

  /// Schema version of the manifest document.
  final int manifestVersion;

  /// SPDX identifier of the tool's licence.
  final String? license;

  /// Optional maintainer notes (e.g. known limitations).
  final String? notes;

  bool get isInstalledCapable => providers.isNotEmpty;
  bool get supportsInstall => capabilities.contains('install');
  bool get supportsUninstall => capabilities.contains('uninstall');
  bool get supportsUpdate => capabilities.contains('update');
  bool get supportsVersionSwitch => capabilities.contains('switch_version');

  bool get isSupported => capabilities.isNotEmpty || detection.isNotEmpty;

  /// Capability badges for the UI.
  List<String> get sortedCapabilities {
    const order = <String>[
      'detect',
      'version_list',
      'install',
      'uninstall',
      'update',
      'switch_version',
      'verify',
      'project_versions',
      'rollback',
    ];
    final list = capabilities.toList()
      ..sort((a, b) {
        final ai = order.indexOf(a);
        final bi = order.indexOf(b);
        if (ai == -1 && bi == -1) return a.compareTo(b);
        if (ai == -1) return 1;
        if (bi == -1) return -1;
        return ai.compareTo(bi);
      });
    return list;
  }

  factory ToolManifest.fromJson(Map<String, dynamic> json) {
    return ToolManifest(
      id: json['id'] as String,
      name: json['name'] as String,
      category: ToolCategory.tryParse(json['category'] as String?) ??
          ToolCategory.developerTool,
      description: json['description'] as String? ?? '',
      website: json['website'] as String? ?? '',
      documentation: json['documentation'] as String? ?? '',
      platforms: PlatformSupport.fromJson(
        (json['platforms'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
      ),
      detection: ((json['detection'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(DetectionRule.fromJson)
          .toList(growable: false),
      providers: ((json['providers'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(InstallationProvider.fromJson)
          .toList(growable: false),
      capabilities: Set<String>.unmodifiable(_stringList(json['capabilities'])),
      executables: _stringList(json['executables']),
      versionCommand: json['versionCommand'] == null
          ? null
          : _stringList(json['versionCommand']),
      versionPattern: json['versionPattern'] as String?,
      requiresElevation: json['requiresElevation'] as bool? ?? false,
      dependencies: ((json['dependencies'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(ToolDependency.fromJson)
          .toList(growable: false),
      resources: ((json['resources'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(ResourceLink.fromJson)
          .toList(growable: false),
      tags: _stringList(json['tags']),
      manifestVersion: json['manifestVersion'] as int? ?? 1,
      license: json['license'] as String?,
      notes: json['notes'] as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'manifestVersion': manifestVersion,
        'id': id,
        'name': name,
        'category': category.id,
        'description': description,
        'website': website,
        'documentation': documentation,
        'platforms': platforms.toJson(),
        'executables': executables,
        if (versionCommand != null) 'versionCommand': versionCommand,
        if (versionPattern != null) 'versionPattern': versionPattern,
        'requiresElevation': requiresElevation,
        'detection': detection.map((d) => d.toJson()).toList(),
        'providers': providers.map((p) => p.toJson()).toList(),
        'capabilities': sortedCapabilities,
        'dependencies': dependencies.map((d) => d.toJson()).toList(),
        'resources': resources.map((r) => r.toJson()).toList(),
        if (tags.isNotEmpty) 'tags': tags,
        if (license != null) 'license': license,
        if (notes != null) 'notes': notes,
      };

  /// Returns a copy with a different capability set (used after validation
  /// prunes capabilities that cannot be honoured).
  ToolManifest withCapabilities(Set<String> newCapabilities) => ToolManifest(
        id: id,
        name: name,
        category: category,
        description: description,
        website: website,
        documentation: documentation,
        platforms: platforms,
        detection: detection,
        providers: providers,
        capabilities: Set<String>.unmodifiable(newCapabilities),
        executables: executables,
        versionCommand: versionCommand,
        versionPattern: versionPattern,
        requiresElevation: requiresElevation,
        dependencies: dependencies,
        resources: resources,
        tags: tags,
        manifestVersion: manifestVersion,
        license: license,
        notes: notes,
      );
}

/// Framework-specific manifest data, layered on top of [ToolManifest].
class FrameworkManifest {
  const FrameworkManifest({
    required this.tool,
    required this.ecosystem,
    required this.installInstructions,
    this.requires = const <ToolDependency>[],
    this.scaffoldCommand,
    this.platforms = const <String>[],
  });

  /// The base tool manifest that describes detection and providers.
  final ToolManifest tool;

  /// `node`, `php`, `python`, `dart`, `dotnet`, `ruby`, `rust`, `java`.
  final String ecosystem;

  /// Human-readable installation instructions (shown in the inspector).
  final List<String> installInstructions;

  /// Runtime/tool dependencies required before scaffolding a project.
  final List<ToolDependency> requires;

  /// Optional documented scaffold command (arguments only, never a shell line).
  final List<String>? scaffoldCommand;

  /// Supported target platforms (web, desktop, mobile, server).
  final List<String> platforms;

  factory FrameworkManifest.fromJson(Map<String, dynamic> json) {
    final toolJson = (json['tool'] as Map<String, dynamic>?) ?? json;
    final runtime = (json['requires'] as List<dynamic>?) ?? const <dynamic>[];
    return FrameworkManifest(
      tool: ToolManifest.fromJson(toolJson),
      ecosystem: json['ecosystem'] as String? ?? 'unknown',
      installInstructions: _stringList(json['installInstructions']),
      requires: runtime
          .whereType<Map<String, dynamic>>()
          .map(ToolDependency.fromJson)
          .toList(growable: false),
      scaffoldCommand: json['scaffoldCommand'] == null
          ? null
          : _stringList(json['scaffoldCommand']),
      platforms: _stringList(json['platforms']),
    );
  }
}

List<String> _stringList(Object? value) {
  if (value is List) {
    return value
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }
  return const <String>[];
}
