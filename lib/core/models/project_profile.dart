/// Project profile models.
///
/// A profile pins a set of tool versions and environment variables for a
/// project. Activating a profile changes the *variable overlay DevPilot stores
/// and can apply to its own managed shells*; it never claims to isolate an
/// arbitrary process started outside DevPilot.
library;

import 'dart:convert';

/// A single environment variable a profile wants to set.
class ProfileVariable {
  const ProfileVariable({required this.name, required this.value});

  final String name;
  final String value;

  factory ProfileVariable.fromJson(Map<String, dynamic> json) =>
      ProfileVariable(
        name: json['name'] as String,
        value: json['value'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{'name': name, 'value': value};
}

/// A pinned tool version inside a profile.
class ProfileToolPin {
  const ProfileToolPin({
    required this.toolId,
    this.version,
    this.installPath,
    this.required = true,
  });

  final String toolId;
  final String? version;
  final String? installPath;
  final bool required;

  factory ProfileToolPin.fromJson(Map<String, dynamic> json) => ProfileToolPin(
        toolId: json['toolId'] as String,
        version: json['version'] as String?,
        installPath: json['installPath'] as String?,
        required: json['required'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'toolId': toolId,
        if (version != null) 'version': version,
        if (installPath != null) 'installPath': installPath,
        'required': required,
      };
}

/// A development profile.
class ProjectProfile {
  const ProjectProfile({
    this.id,
    required this.name,
    this.description = '',
    this.projectPath,
    this.tools = const <ProfileToolPin>[],
    this.variables = const <ProfileVariable>[],
    required this.createdAt,
    required this.updatedAt,
    this.isActive = false,
    this.templateId,
    this.colorValue,
  });

  final int? id;
  final String name;
  final String description;
  final String? projectPath;
  final List<ProfileToolPin> tools;
  final List<ProfileVariable> variables;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isActive;
  final String? templateId;

  /// Optional accent colour (ARGB) for the profile card.
  final int? colorValue;

  ProjectProfile copyWith({
    int? id,
    String? name,
    String? description,
    String? projectPath,
    List<ProfileToolPin>? tools,
    List<ProfileVariable>? variables,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isActive,
    String? templateId,
    int? colorValue,
  }) {
    return ProjectProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      projectPath: projectPath ?? this.projectPath,
      tools: tools ?? this.tools,
      variables: variables ?? this.variables,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isActive: isActive ?? this.isActive,
      templateId: templateId ?? this.templateId,
      colorValue: colorValue ?? this.colorValue,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'schema': 'devpilot.profile.v1',
        'name': name,
        'description': description,
        if (projectPath != null) 'projectPath': projectPath,
        'tools': tools.map((t) => t.toJson()).toList(),
        'variables': variables.map((v) => v.toJson()).toList(),
        if (templateId != null) 'templateId': templateId,
        if (colorValue != null) 'colorValue': colorValue,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  String encodePretty() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory ProjectProfile.fromJson(Map<String, dynamic> json) {
    final tools = (json['tools'] as List<dynamic>?) ?? const <dynamic>[];
    final variables = (json['variables'] as List<dynamic>?) ?? const <dynamic>[];
    return ProjectProfile(
      name: json['name'] as String? ?? 'Untitled profile',
      description: json['description'] as String? ?? '',
      projectPath: json['projectPath'] as String?,
      tools: tools
          .whereType<Map<String, dynamic>>()
          .map(ProfileToolPin.fromJson)
          .toList(growable: false),
      variables: variables
          .whereType<Map<String, dynamic>>()
          .map(ProfileVariable.fromJson)
          .toList(growable: false),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      templateId: json['templateId'] as String?,
      colorValue: (json['colorValue'] as num?)?.toInt(),
    );
  }
}

/// A missing or misconfigured dependency inside a profile.
class ProfileIssue {
  const ProfileIssue({
    required this.toolId,
    required this.message,
    this.severity = ProfileIssueSeverity.warning,
    this.recommendedAction,
  });

  final String toolId;
  final String message;
  final ProfileIssueSeverity severity;
  final String? recommendedAction;
}

/// Severity of a [ProfileIssue].
enum ProfileIssueSeverity {
  info('info', 'Info'),
  warning('warning', 'Warning'),
  error('error', 'Missing required dependency');

  const ProfileIssueSeverity(this.id, this.label);

  final String id;
  final String label;
}

/// Built-in profile starting points shown in the profile wizard.
class ProfileTemplate {
  const ProfileTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.tools,
    required this.variables,
    required this.icon,
  });

  final String id;
  final String name;
  final String description;
  final List<ProfileToolPin> tools;
  final List<ProfileVariable> variables;

  /// Key into the icon registry in the UI.
  final String icon;

  static const List<ProfileTemplate> builtIn = <ProfileTemplate>[
    ProfileTemplate(
      id: 'flutter',
      name: 'Flutter Development',
      description: 'Flutter + Dart SDK, Android SDK, Java JDK 17 and platform tools.',
      icon: 'flutter',
      tools: <ProfileToolPin>[
        ProfileToolPin(toolId: 'flutter_sdk'),
        ProfileToolPin(toolId: 'dart'),
        ProfileToolPin(toolId: 'android_sdk'),
        ProfileToolPin(toolId: 'java', version: '17'),
        ProfileToolPin(toolId: 'git'),
      ],
      variables: <ProfileVariable>[
        ProfileVariable(name: 'FLUTTER_SUPPRESS_ANALYTICS', value: 'true'),
      ],
    ),
    ProfileTemplate(
      id: 'laravel',
      name: 'Laravel Development',
      description: 'PHP 8.3, Composer, Node.js LTS and npm for the front-end build.',
      icon: 'php',
      tools: <ProfileToolPin>[
        ProfileToolPin(toolId: 'php', version: '8.3'),
        ProfileToolPin(toolId: 'composer'),
        ProfileToolPin(toolId: 'nodejs'),
        ProfileToolPin(toolId: 'npm'),
        ProfileToolPin(toolId: 'git'),
      ],
      variables: <ProfileVariable>[],
    ),
    ProfileTemplate(
      id: 'python',
      name: 'Python Backend',
      description: 'Python 3.12, uv and pip for Django / FastAPI services.',
      icon: 'python',
      tools: <ProfileToolPin>[
        ProfileToolPin(toolId: 'python', version: '3.12'),
        ProfileToolPin(toolId: 'uv'),
        ProfileToolPin(toolId: 'git'),
      ],
      variables: <ProfileVariable>[
        ProfileVariable(name: 'PYTHONUTF8', value: '1'),
      ],
    ),
    ProfileTemplate(
      id: 'nodejs',
      name: 'Node.js Web',
      description: 'Node.js LTS, pnpm and TypeScript tooling for web applications.',
      icon: 'nodejs',
      tools: <ProfileToolPin>[
        ProfileToolPin(toolId: 'nodejs'),
        ProfileToolPin(toolId: 'pnpm'),
        ProfileToolPin(toolId: 'typescript'),
      ],
      variables: <ProfileVariable>[
        ProfileVariable(name: 'NODE_ENV', value: 'development'),
      ],
    ),
    ProfileTemplate(
      id: 'rust',
      name: 'Rust Systems',
      description: 'Rust toolchain and Cargo with the MSVC linker prerequisites.',
      icon: 'rust',
      tools: <ProfileToolPin>[
        ProfileToolPin(toolId: 'rust'),
        ProfileToolPin(toolId: 'cargo'),
        ProfileToolPin(toolId: 'cmake'),
      ],
      variables: <ProfileVariable>[],
    ),
    ProfileTemplate(
      id: 'dotnet',
      name: '.NET Desktop',
      description: '.NET SDK 8 for ASP.NET Core and Windows desktop development.',
      icon: 'dotnet',
      tools: <ProfileToolPin>[
        ProfileToolPin(toolId: 'dotnet_sdk', version: '8'),
        ProfileToolPin(toolId: 'nuget'),
        ProfileToolPin(toolId: 'git'),
      ],
      variables: <ProfileVariable>[
        ProfileVariable(name: 'DOTNET_CLI_TELEMETRY_OPTOUT', value: '1'),
      ],
    ),
  ];
}
