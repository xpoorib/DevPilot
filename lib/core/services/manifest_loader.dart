/// Loads and validates bundled manifests from Flutter assets.
///
/// Manifests are the only source of tool metadata. They are validated before any
/// code path uses them; invalid manifests are reported in Diagnostics rather
/// than silently ignored.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/security/manifest_schema.dart';

/// Loads manifests from the asset bundle.
class ManifestLoader {
  ManifestLoader({
    required this.bundle,
    this.schema = const ManifestSchema(),
  });

  final AssetBundle bundle;
  final ManifestSchema schema;

  /// Asset paths for the tool catalogue.
  static const List<String> toolManifestAssets = <String>[
    'assets/manifests/tools/languages.json',
    'assets/manifests/tools/sdks_runtimes.json',
    'assets/manifests/tools/package_managers.json',
    'assets/manifests/tools/developer_tools.json',
  ];

  /// Asset path for frameworks (a list document with an `items` array).
  static const String frameworkManifestAsset = 'assets/manifests/frameworks/frameworks.json';

  /// Loads the tool catalogue.
  Future<ManifestBatchResult> loadToolManifests() async {
    final documents = <String, Map<String, dynamic>>{};
    final readErrors = <String>[];
    for (final asset in toolManifestAssets) {
      try {
        final content = await bundle.loadString(asset);
        final decoded = jsonDecode(content);
        if (decoded is! List) {
          readErrors.add('$asset: expected a JSON array of tool manifests.');
          continue;
        }
        for (final item in decoded) {
          if (item is! Map<String, dynamic>) {
            readErrors.add('$asset: array item is not an object.');
            continue;
          }
          final id = item['id'];
          if (id is! String || id.isEmpty) {
            readErrors.add('$asset: manifest without an id.');
            continue;
          }
          documents['$asset#$id'] = item;
        }
      } on FlutterError catch (error) {
        readErrors.add('$asset: asset missing (${error.message}).');
      } on FormatException catch (error) {
        readErrors.add('$asset: invalid JSON (${error.message}).');
      }
    }
    final batch = schema.validateAll(documents);
    if (readErrors.isEmpty) return batch;
    return ManifestBatchResult(
      manifests: batch.manifests,
      warnings: batch.warnings,
      errors: <String>[...readErrors, ...batch.errors],
    );
  }

  /// Loads framework definitions.
  Future<FrameworkCatalogueResult> loadFrameworkManifests() async {
    final documents = <String, Map<String, dynamic>>{};
    final errors = <String>[];
    final warnings = <String>[];
    try {
      final content = await bundle.loadString(frameworkManifestAsset);
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) {
        return const FrameworkCatalogueResult(
          frameworks: <FrameworkManifest>[],
          warnings: <String>[],
          errors: <String>['Framework manifest must be an object with an "items" array.'],
        );
      }
      final items = decoded['items'];
      if (items is! List) {
        return const FrameworkCatalogueResult(
          frameworks: <FrameworkManifest>[],
          warnings: <String>[],
          errors: <String>['Framework manifest has no "items" array.'],
        );
      }
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final id = item['tool'] is Map<String, dynamic>
            ? (item['tool'] as Map<String, dynamic>)['id']
            : item['id'];
        if (id is! String) {
          errors.add('A framework entry has no tool id.');
          continue;
        }
        documents[id] = item;
      }
    } on FlutterError catch (error) {
      return FrameworkCatalogueResult(
        frameworks: const <FrameworkManifest>[],
        warnings: warnings,
        errors: <String>['Framework manifest asset missing (${error.message}).'],
      );
    } on FormatException catch (error) {
      return FrameworkCatalogueResult(
        frameworks: const <FrameworkManifest>[],
        warnings: warnings,
        errors: <String>['Framework manifest is not valid JSON (${error.message}).'],
      );
    }

    final frameworks = <FrameworkManifest>[];
    for (final entry in documents.entries) {
      final toolJson = (entry.value['tool'] as Map<String, dynamic>?) ?? entry.value;
      final validation = schema.validateMap(toolJson, source: 'framework:${entry.key}');
      warnings.addAll(validation.warnings.map((w) => 'framework:${entry.key}: $w'));
      if (!validation.isValid) {
        errors.addAll(validation.errors.map((e) => 'framework:${entry.key}: $e'));
        continue;
      }
      final merged = <String, dynamic>{
        ...entry.value,
        'tool': validation.manifest!.toJson(),
      };
      try {
        final framework = FrameworkManifest.fromJson(merged);
        if (framework.ecosystem == 'unknown' || framework.ecosystem.isEmpty) {
          errors.add('framework:${entry.key}: missing ecosystem.');
          continue;
        }
        frameworks.add(framework);
      } on Object catch (error) {
        errors.add('framework:${entry.key}: $error');
      }
    }
    frameworks.sort((a, b) => a.tool.name.compareTo(b.tool.name));
    return FrameworkCatalogueResult(
      frameworks: frameworks,
      warnings: warnings,
      errors: errors,
    );
  }
}

/// Framework loading result.
class FrameworkCatalogueResult {
  const FrameworkCatalogueResult({
    required this.frameworks,
    required this.warnings,
    required this.errors,
  });

  final List<FrameworkManifest> frameworks;
  final List<String> warnings;
  final List<String> errors;

  /// Distinct ecosystems ordered by frequency.
  List<String> get ecosystems {
    final counts = <String, int>{};
    for (final framework in frameworks) {
      counts.update(framework.ecosystem, (v) => v + 1, ifAbsent: () => 1);
    }
    final keys = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return keys;
  }
}

/// Thrown when the catalogue is unusable (missing or entirely invalid).
class CatalogueUnavailableException extends DevPilotException {
  CatalogueUnavailableException(List<String> errors)
      : super(
          'The bundled tool catalogue could not be loaded.',
          code: 'devpilot.catalogue',
          details: errors.join('\n'),
        );
}
