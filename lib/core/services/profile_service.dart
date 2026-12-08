/// Project profile management.
///
/// Profiles are a *declaration of intent*: they pin tool versions and a set of
/// environment variables. Activating a profile records the active profile, can
/// apply version pins that DevPilot manages, and writes a project marker file.
/// It never claims to sandbox processes started outside DevPilot, and it refuses
/// to write process-isolation guarantees into project files.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:devpilot/core/database/installation_repository.dart';
import 'package:devpilot/core/database/profile_repository.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/project_profile.dart';
import 'package:devpilot/core/services/tool_service.dart';
import 'package:devpilot/core/services/version_service.dart';
import 'package:devpilot/core/utilities/path_utils.dart';
import 'package:devpilot/core/utilities/version_comparator.dart';

/// Result of validating a profile against the machine.
class ProfileValidation {
  const ProfileValidation({
    required this.profile,
    required this.issues,
    required this.resolved,
  });

  final ProjectProfile profile;
  final List<ProfileIssue> issues;

  /// Tool id → resolved installation for satisfied pins.
  final Map<String, ToolInstallation> resolved;

  bool get isSatisfied => issues.isEmpty;

  List<ProfileIssue> get missingRequired => issues
      .where((issue) => issue.severity == ProfileIssueSeverity.error)
      .toList(growable: false);
}

/// Creates, validates and activates project profiles.
class ProfileService {
  ProfileService({
    required this.repository,
    required this.installationRepository,
    required this.toolService,
    required this.versionService,
    required this.projectPinRepository,
  });

  final ProfileRepository repository;
  final InstallationRepository installationRepository;
  final ToolService toolService;
  final VersionService versionService;
  final ProjectVersionPinRepository projectPinRepository;

  List<ProjectProfile> all() => repository.all();

  /// Creates a profile from a template.
  ProjectProfile fromTemplate(ProfileTemplate template, {String? name}) {
    final now = DateTime.now();
    return ProjectProfile(
      name: name ?? template.name,
      description: template.description,
      tools: template.tools,
      variables: template.variables,
      templateId: template.id,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Validates a name and persists a new profile.
  ProjectProfile create(ProjectProfile profile) {
    final name = profile.name.trim();
    if (name.isEmpty) {
      throw const ValidationException('A profile needs a name.');
    }
    if (repository.nameExists(name)) {
      throw ValidationException('A profile named "$name" already exists.');
    }
    _validateVariables(profile.variables);
    final now = DateTime.now();
    return repository.insert(
      profile.copyWith(name: name, createdAt: now, updatedAt: now),
    );
  }

  ProjectProfile update(ProjectProfile profile) {
    final name = profile.name.trim();
    if (name.isEmpty) {
      throw const ValidationException('A profile needs a name.');
    }
    if (repository.nameExists(name, excludingId: profile.id)) {
      throw ValidationException('A profile named "$name" already exists.');
    }
    _validateVariables(profile.variables);
    if (profile.projectPath != null && profile.projectPath!.isNotEmpty) {
      PathValidator.validate(profile.projectPath!, field: 'project folder');
    }
    return repository.update(profile.copyWith(updatedAt: DateTime.now()));
  }

  void _validateVariables(List<ProfileVariable> variables) {
    final seen = <String>{};
    for (final variable in variables) {
      final name = variable.name.trim();
      if (name.isEmpty) {
        throw const ValidationException('Environment variable names must not be empty.');
      }
      if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name)) {
        throw ValidationException('"$name" is not a valid environment variable name.');
      }
      final key = name.toUpperCase();
      if (!seen.add(key)) {
        throw ValidationException('The variable "$name" is defined twice.');
      }
      if (variable.value.contains('\u0000')) {
        throw ValidationException('The value of "$name" contains a null byte.');
      }
    }
  }

  void delete(int id) => repository.delete(id);

  /// Duplicates a profile.
  ProjectProfile duplicate(int id) => repository.duplicate(id);

  /// Exports a profile to a JSON file inside [directory].
  Future<String> exportTo(int id, String directory) async {
    final profile = repository.byId(id);
    if (profile == null) {
      throw InstallationNotFoundException('profile:$id');
    }
    final target = Directory(directory);
    if (!await target.exists()) await target.create(recursive: true);
    final safeName = profile.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');
    final file = File(p.join(target.path, 'devpilot-profile-$safeName.json'));
    await file.writeAsString(profile.encodePretty());
    return file.path;
  }

  /// Imports a profile from JSON.
  ///
  /// Unknown tool ids are reported as issues instead of silently dropped.
  Future<ProjectProfile> importFromJson(String jsonText, {String? renameTo}) async {
    Map<String, dynamic> decoded;
    try {
      final raw = jsonDecode(jsonText);
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('Root must be a JSON object');
      }
      decoded = raw;
    } on FormatException catch (error) {
      throw ValidationException('The profile file is not valid JSON.', details: error.message);
    }
    final profile = ProjectProfile.fromJson(decoded);
    var name = renameTo ?? profile.name;
    var counter = 2;
    while (repository.nameExists(name)) {
      name = '${profile.name} ($counter)';
      counter++;
    }
    final now = DateTime.now();
    return create(
      profile.copyWith(
        id: null,
        name: name,
        isActive: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Validates a profile against the installed tools.
  ProfileValidation validate(ProjectProfile profile) {
    final issues = <ProfileIssue>[];
    final resolved = <String, ToolInstallation>{};
    for (final pin in profile.tools) {
      final manifest = toolService.manifestFor(pin.toolId);
      if (manifest == null) {
        if (pin.required) {
          issues.add(
            ProfileIssue(
              toolId: pin.toolId,
              message: '"${pin.toolId}" is not part of the DevPilot catalogue.',
              severity: ProfileIssueSeverity.error,
            ),
          );
        }
        continue;
      }
      final installations = installationRepository.byTool(pin.toolId);
      if (installations.isEmpty) {
        issues.add(
          ProfileIssue(
            toolId: pin.toolId,
            message: '${manifest.name} is not installed.',
            severity: pin.required ? ProfileIssueSeverity.error : ProfileIssueSeverity.warning,
            recommendedAction: 'Install ${manifest.name} from the ${manifest.category.label} section.',
          ),
        );
        continue;
      }
      if (pin.version == null) {
        final sorted = installations.toList()
          ..sort((a, b) => compareVersionStrings(b.version, a.version));
        resolved[pin.toolId] = sorted.first;
        continue;
      }
      final exact = installations.where((i) => i.version == pin.version).toList();
      if (exact.isNotEmpty) {
        resolved[pin.toolId] = exact.first;
        continue;
      }
      final compatible = installations.where((i) => _minorMatches(i.version, pin.version!)).toList();
      if (compatible.isNotEmpty) {
        resolved[pin.toolId] = compatible.first;
        issues.add(
          ProfileIssue(
            toolId: pin.toolId,
            message: '${manifest.name} ${pin.version} was requested; using '
                '${compatible.first.version} from the same minor line.',
            severity: ProfileIssueSeverity.info,
          ),
        );
        continue;
      }
      issues.add(
        ProfileIssue(
          toolId: pin.toolId,
          message: '${manifest.name} ${pin.version} is pinned but only '
              '${installations.map((i) => i.version).join(', ')} '
              '${installations.length == 1 ? 'is' : 'are'} installed.',
          severity: pin.required ? ProfileIssueSeverity.error : ProfileIssueSeverity.warning,
          recommendedAction: 'Install version ${pin.version} from the Version Manager.',
        ),
      );
    }

    if (profile.projectPath != null && profile.projectPath!.isNotEmpty) {
      if (!Directory(profile.projectPath!).existsSync()) {
        issues.add(
          ProfileIssue(
            toolId: 'profile',
            message: 'The project folder ${profile.projectPath} does not exist.',
            severity: ProfileIssueSeverity.warning,
          ),
        );
      }
    }
    return ProfileValidation(profile: profile, issues: issues, resolved: resolved);
  }

  bool _minorMatches(String installed, String requested) {
    try {
      final a = Version.parse(installed);
      final b = Version.parse(requested);
      return a.major == b.major && a.minor == b.minor;
    } on Object {
      return false;
    }
  }

  /// Activates [id].
  ///
  /// Optionally writes a `.devpilot/versions.json` marker and per-project pins
  /// when a project folder is associated and [writeProjectMarker] is true.
  Future<ProfileActivationResult> activate(
    int id, {
    required bool writeProjectMarker,
  }) async {
    final profile = repository.byId(id);
    if (profile == null) {
      throw InstallationNotFoundException('profile:$id');
    }
    final validation = validate(profile);
    if (validation.missingRequired.isNotEmpty) {
      return ProfileActivationResult(
        success: false,
        message: 'The profile has missing required dependencies. Resolve them first.',
        validation: validation,
      );
    }

    repository.activate(id);
    String? markerPath;
    if (writeProjectMarker && profile.projectPath != null && profile.projectPath!.isNotEmpty) {
      final pins = <String, String>{};
      for (final pin in profile.tools) {
        final resolved = validation.resolved[pin.toolId];
        if (resolved != null) pins[pin.toolId] = resolved.version;
        if (pin.version != null) {
          projectPinRepository.pin(profile.projectPath!, pin.toolId, pin.version!);
        }
      }
      markerPath = await versionService.writeProjectMarker(profile.projectPath!, pins);
    }
    return ProfileActivationResult(
      success: true,
      message: '${profile.name} is now the active profile.',
      validation: validation,
      markerPath: markerPath,
    );
  }

  void deactivate() => repository.deactivateAll();

  /// Variables from the active profile, used for the DevPilot shell overlay.
  Map<String, String> activeVariables() {
    final profile = repository.active();
    if (profile == null) return const <String, String>{};
    return <String, String>{
      for (final variable in profile.variables) variable.name: variable.value,
    };
  }
}

/// Result of activating a profile.
class ProfileActivationResult {
  const ProfileActivationResult({
    required this.success,
    required this.message,
    required this.validation,
    this.markerPath,
  });

  final bool success;
  final String message;
  final ProfileValidation validation;
  final String? markerPath;
}
