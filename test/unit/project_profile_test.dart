import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:devpilot/core/models/project_profile.dart';

void main() {
  final created = DateTime.utc(2026, 2, 1, 9, 30);
  final updated = DateTime.utc(2026, 2, 2, 10, 45);

  ProjectProfile sample() => ProjectProfile(
        id: 7,
        name: 'Laravel API',
        description: 'PHP service with a Node front-end build',
        projectPath: r'C:\dev\laravel-api',
        tools: const <ProfileToolPin>[
          ProfileToolPin(toolId: 'php', version: '8.3'),
          ProfileToolPin(toolId: 'composer'),
          ProfileToolPin(toolId: 'nodejs', required: false),
        ],
        variables: const <ProfileVariable>[
          ProfileVariable(name: 'APP_ENV', value: 'local'),
        ],
        createdAt: created,
        updatedAt: updated,
        isActive: true,
        templateId: 'laravel',
      );

  group('JSON round-trip', () {
    test('encodes a versioned document', () {
      final json = sample().toJson();
      expect(json['schema'], 'devpilot.profile.v1');
      expect(json['name'], 'Laravel API');
      expect(json['tools'], hasLength(3));
      expect(json['variables'], hasLength(1));
    });

    test('decodes back to an equivalent profile', () {
      final json = jsonDecode(sample().encodePretty()) as Map<String, dynamic>;
      final decoded = ProjectProfile.fromJson(json);

      expect(decoded.name, 'Laravel API');
      expect(decoded.description, sample().description);
      expect(decoded.projectPath, r'C:\dev\laravel-api');
      expect(decoded.tools.map((t) => t.toolId), <String>['php', 'composer', 'nodejs']);
      expect(decoded.tools.first.version, '8.3');
      expect(decoded.tools.last.required, isFalse);
      expect(decoded.variables.single.name, 'APP_ENV');
      expect(decoded.templateId, 'laravel');
    });

    test('pretty output is stable and re-parseable', () {
      final pretty = sample().encodePretty();
      expect(pretty, contains('\n  "schema"'));
      final reparsed = ProjectProfile.fromJson(
        jsonDecode(pretty) as Map<String, dynamic>,
      );
      expect(reparsed.encodePretty(), pretty);
    });

    test('a document missing optional fields still decodes', () {
      final minimal = ProjectProfile.fromJson(<String, dynamic>{'name': 'Barebones'});
      expect(minimal.name, 'Barebones');
      expect(minimal.tools, isEmpty);
      expect(minimal.variables, isEmpty);
      expect(minimal.description, isEmpty);
      expect(minimal.createdAt, isNotNull);
    });

    test('malformed timestamps fall back to now instead of throwing', () {
      final decoded = ProjectProfile.fromJson(<String, dynamic>{
        'name': 'Broken dates',
        'createdAt': 'not-a-date',
        'updatedAt': 'also-bad',
      });
      expect(decoded.createdAt, isNotNull);
      expect(decoded.updatedAt, isNotNull);
    });
  });

  group('copyWith', () {
    test('changes only the supplied fields', () {
      final original = sample();
      final renamed = original.copyWith(name: 'Renamed');
      expect(renamed.name, 'Renamed');
      expect(renamed.id, original.id);
      expect(renamed.tools, original.tools);
      expect(renamed.projectPath, original.projectPath);
      expect(renamed.variables, original.variables);
    });
  });

  group('templates', () {
    test('every built-in template has an id, tools and a description', () {
      expect(ProfileTemplate.builtIn, isNotEmpty);
      final ids = <String>{};
      for (final template in ProfileTemplate.builtIn) {
        expect(template.name.trim(), isNotEmpty);
        expect(template.description.trim(), isNotEmpty);
        expect(template.tools, isNotEmpty);
        expect(ids.add(template.id), isTrue, reason: 'duplicate template ${template.id}');
      }
    });

    test('template pins only reference real catalogue tool ids', () {
      // Guard the documented ids used by the built-in templates. The manifest
      // test validates the catalogue itself; this keeps templates in sync.
      const known = <String>{
        'flutter_sdk',
        'dart',
        'android_sdk',
        'java',
        'java_jdk',
        'git',
        'php',
        'composer',
        'nodejs',
        'npm',
        'python',
        'uv',
        'pnpm',
        'typescript',
        'rust',
        'rust_toolchain',
        'cargo',
        'cmake',
        'dotnet_sdk',
        'nuget',
      };
      for (final template in ProfileTemplate.builtIn) {
        for (final pin in template.tools) {
          expect(
            known,
            contains(pin.toolId),
            reason: 'template ${template.id} references unknown tool ${pin.toolId}',
          );
        }
      }
    });

    test('variable names in templates are valid environment identifiers', () {
      final pattern = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');
      for (final template in ProfileTemplate.builtIn) {
        for (final variable in template.variables) {
          expect(pattern.hasMatch(variable.name), isTrue, reason: variable.name);
        }
      }
    });
  });
}
