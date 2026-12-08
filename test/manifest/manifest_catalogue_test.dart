import 'dart:convert';
import 'dart:io';

import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/security/manifest_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Package root, resolved by walking up from the current directory until the
/// pubspec is found. `flutter test` normally runs from the package root, but
/// this keeps the test correct under any runner that does not.
final String _packageRoot = () {
  var directory = Directory.current.absolute;
  for (var depth = 0; depth < 6; depth++) {
    if (File(p.join(directory.path, 'pubspec.yaml')).existsSync()) {
      return directory.path;
    }
    final parent = directory.parent;
    if (parent.path == directory.path) break;
    directory = parent;
  }
  return Directory.current.path;
}();

/// Reads a manifest document straight from the repository working tree so the
/// test does not need a Flutter asset bundle.
Map<String, dynamic> _read(String relative) {
  final file = File(p.join(_packageRoot, relative));
  expect(file.existsSync(), isTrue, reason: 'missing ${file.path}');
  final decoded = jsonDecode(file.readAsStringSync());
  expect(decoded, isA<Map<String, dynamic>>());
  return decoded as Map<String, dynamic>;
}

List<Map<String, dynamic>> _readList(String relative) {
  final file = File(p.join(_packageRoot, relative));
  expect(file.existsSync(), isTrue, reason: 'missing ${file.path}');
  final decoded = jsonDecode(file.readAsStringSync());
  expect(decoded, isA<List<dynamic>>());
  return (decoded as List<dynamic>).cast<Map<String, dynamic>>();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final schema = ManifestSchema();
  const toolFiles = <String>[
    'assets/manifests/tools/languages.json',
    'assets/manifests/tools/sdks_runtimes.json',
    'assets/manifests/tools/package_managers.json',
    'assets/manifests/tools/developer_tools.json',
  ];

  group('tool catalogue', () {
    test('every tool manifest is valid and uniquely identified', () {
      final seen = <String, String>{};
      var total = 0;

      for (final file in toolFiles) {
        for (final json in _readList(file)) {
          total++;
          final result = schema.validateMap(json, source: '$file#${json['id']}');
          expect(
            result.errors,
            isEmpty,
            reason: '$file → ${json['id']}: ${result.errors.join('; ')}',
          );
          expect(result.isValid, isTrue);
          final id = result.manifest!.id;
          expect(seen.containsKey(id), isFalse, reason: 'duplicate id "$id" in $file and ${seen[id]}');
          seen[id] = file;
        }
      }

      expect(total, greaterThanOrEqualTo(60), reason: 'catalogue shrank unexpectedly');
      expect(seen.keys, containsAll(<String>['nodejs', 'python', 'git', 'winget', 'flutter_sdk']));
    });

    test('categories cover every tool-backed module', () {
      final categories = <ToolCategory>{};
      for (final file in toolFiles) {
        for (final json in _readList(file)) {
          categories.add(schema.validateMap(json).manifest!.category);
        }
      }
      // Frameworks are catalogue entries too, but they live in
      // frameworks.json and are not tool manifests, so `framework` is not a
      // category any tool manifest carries.
      expect(
        categories,
        containsAll(
          ToolCategory.values.where((c) => c != ToolCategory.framework),
        ),
      );
      expect(categories, isNot(contains(ToolCategory.framework)));
    });

    test('providers reference implemented adapter kinds only', () {
      for (final file in toolFiles) {
        for (final json in _readList(file)) {
          final manifest = ManifestSchema().validateMap(json).manifest!;
          for (final provider in manifest.providers) {
            expect(
              ManifestSchema.providerKinds,
              contains(provider.kind),
              reason: '${manifest.id} declares unknown provider kind ${provider.kind}',
            );
            if (provider.isArchive) {
              expect(
                provider.downloadUrlTemplate,
                isNotNull,
                reason: '${manifest.id} archive provider needs a download URL',
              );
              expect(
                provider.archiveKind,
                isNotNull,
                reason: '${manifest.id} archive provider needs an archiveKind',
              );
            } else {
              expect(
                provider.packageId,
                isNotNull,
                reason: '${manifest.id} ${provider.kind} provider needs a packageId',
              );
            }
          }
        }
      }
    });

    test('capabilities only use the documented set', () {
      for (final file in toolFiles) {
        for (final json in _readList(file)) {
          final manifest = ManifestSchema().validateMap(json).manifest!;
          for (final capability in manifest.capabilities) {
            expect(
              ManifestSchema.capabilityNames,
              contains(capability),
              reason: '${manifest.id} declares unknown capability "$capability"',
            );
          }
        }
      }
    });

    test('every downloadable archive is https', () {
      for (final file in toolFiles) {
        for (final json in _readList(file)) {
          final manifest = ManifestSchema().validateMap(json).manifest!;
          for (final provider in manifest.providers.where((p) => p.isArchive)) {
            expect(
              provider.downloadUrlTemplate!.startsWith('https://'),
              isTrue,
              reason: '${manifest.id} archive URL must be https',
            );
            final checksum = provider.checksumUrlTemplate;
            if (checksum != null) {
              expect(checksum.startsWith('https://'), isTrue);
            }
          }
        }
      }
    });

    test('detection executables stay inside the command allowlist', () {
      // ManifestSchema already enforces this; assert that no manifest declares
      // a detection rule the policy would reject at runtime.
      for (final file in toolFiles) {
        for (final json in _readList(file)) {
          final result = schema.validateMap(json);
          for (final error in result.errors) {
            expect(error, isNot(contains('Detection executable rejected')));
          }
        }
      }
    });
  });

  group('framework catalogue', () {
    test('every framework validates and references known tools', () {
      final toolIds = <String>{
        for (final file in toolFiles)
          for (final json in _readList(file)) json['id'] as String,
      };

      final document = _read('assets/manifests/frameworks/frameworks.json');
      expect(document['schema'], 'devpilot.frameworks.v1');
      final items = (document['items'] as List<dynamic>).cast<Map<String, dynamic>>();
      expect(items, isNotEmpty);

      final ids = <String>{};
      for (final json in items) {
        final framework = FrameworkManifest.fromJson(json);
        expect(framework.tool.id.startsWith('framework_'), isTrue);
        expect(ids.add(framework.tool.id), isTrue, reason: 'duplicate ${framework.tool.id}');
        expect(framework.ecosystem, isNotEmpty);
        expect(framework.installInstructions, isNotEmpty);
        for (final requirement in framework.requires) {
          expect(
            toolIds,
            contains(requirement.toolId),
            reason: '${framework.tool.id} requires unknown tool ${requirement.toolId}',
          );
        }
      }
      expect(ids, hasLength(25));
    });
  });

  group('schema rejection behaviour', () {
    test('rejects an id with uppercase letters or spaces', () {
      final json = _readList(toolFiles.first).first;
      for (final badId in <String>['NodeJS', 'node js', '-node', '']) {
        final result = schema.validateMap(<String, dynamic>{...json, 'id': badId});
        expect(result.isValid, isFalse, reason: 'id "$badId"');
      }
    });

    test('rejects a non-https website', () {
      final json = _readList(toolFiles.first).first;
      final result = schema.validateMap(<String, dynamic>{...json, 'website': 'http://example.com'});
      expect(result.isValid, isFalse);
      expect(result.errors.join(), contains('https'));
    });

    test('rejects unknown provider kinds', () {
      final json = _readList(toolFiles.first).first;
      final withProvider = <String, dynamic>{
        ...json,
        'providers': <Map<String, dynamic>>[
          <String, dynamic>{
            'kind': 'apt',
            'id': 'apt-node',
            'label': 'apt',
            'packageManager': 'apt',
            'packageId': 'nodejs',
          },
        ],
      };
      final result = schema.validateMap(withProvider);
      expect(result.isValid, isFalse);
      expect(result.errors.join(), contains('apt'));
    });

    test('rejects a detection executable outside the allowlist', () {
      final json = _readList(toolFiles.first).first;
      final injected = <String, dynamic>{
        ...json,
        'detection': <Map<String, dynamic>>[
          <String, dynamic>{
            'kind': 'probe',
            'executable': 'evil-payload',
            'arguments': <String>['--install'],
          },
        ],
      };
      final result = schema.validateMap(injected);
      expect(
        result.errors.any((e) => e.contains('forbidden') || e.contains('allowlist')),
        isTrue,
        reason: result.errors.join('; '),
      );
    });

    test('rejects an argument that could chain commands', () {
      final json = _readList(toolFiles.first).first;
      final injected = <String, dynamic>{
        ...json,
        'detection': <Map<String, dynamic>>[
          <String, dynamic>{
            'kind': 'probe',
            'executable': 'node',
            'arguments': <String>['-e', 'process.exit(); rm -rf /'],
          },
        ],
      };
      final result = schema.validateMap(injected);
      expect(result.isValid, isFalse, reason: result.errors.join('; '));
    });

    test('flags a malformed version pattern', () {
      final json = _readList(toolFiles.first).first;
      final broken = <String, dynamic>{
        ...json,
        'detection': <Map<String, dynamic>>[
          <String, dynamic>{
            'kind': 'probe',
            'executable': 'node',
            'arguments': <String>['--version'],
            'versionPattern': r'v(\d+\.\d+\.\d+',
          },
        ],
      };
      final result = schema.validateMap(broken);
      expect(result.isValid, isFalse);
      expect(result.errors.join(), contains('RegExp'));
    });
  });
}
