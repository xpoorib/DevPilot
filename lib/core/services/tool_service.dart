/// The single orchestration surface for the tool catalogue.
///
/// The UI talks to [ToolService]; it coordinates manifests, detection, the
/// database, environment inspection and diagnostics. Keeping this in one place
/// makes behaviour testable: every dependency is injected and no method reaches
/// out to `Platform` directly.
library;

import 'dart:async';

import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/database/history_repository.dart';
import 'package:devpilot/core/database/installation_repository.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/services/detection_engine.dart';
import 'package:devpilot/core/services/manifest_loader.dart';
import 'package:devpilot/core/utilities/version_comparator.dart';

/// Aggregate snapshot used by the dashboard and list views.
class CatalogueSnapshot {
  const CatalogueSnapshot({
    required this.manifests,
    required this.frameworks,
    required this.overviews,
    required this.lastScan,
    this.warnings = const <String>[],
    this.errors = const <String>[],
  });

  final List<ToolManifest> manifests;
  final List<FrameworkManifest> frameworks;
  final List<ToolOverview> overviews;
  final DateTime? lastScan;
  final List<String> warnings;
  final List<String> errors;

  int get totalTools => manifests.length;

  List<ToolOverview> byCategory(ToolCategory category) =>
      overviews.where((o) => o.category == category).toList(growable: false);

  int get detectedCount => overviews.where((o) => o.isDetected).length;

  int get installationCount =>
      overviews.fold<int>(0, (sum, o) => sum + o.installations.length);

  int get updatesAvailable => overviews.where((o) => o.updateAvailable).length;

  Set<String> get detectedCategories => <String>{
        for (final overview in overviews)
          if (overview.isDetected) overview.category.id,
      };

  ToolOverview? overviewFor(String toolId) {
    for (final overview in overviews) {
      if (overview.toolId == toolId) return overview;
    }
    return null;
  }
}

/// Orchestrates catalogue loading, detection and persistence.
class ToolService {
  ToolService({
    required this.database,
    required this.installationRepository,
    required this.historyRepository,
    required this.settingsRepository,
    required this.manifestLoader,
    required this.detectionEngine,
    required this.catalogueRepository,
    this.clock = DateTime.now,
  });

  final DevPilotDatabase database;
  final InstallationRepository installationRepository;
  final HistoryRepository historyRepository;
  final SettingsRepository settingsRepository;
  final ManifestLoader manifestLoader;
  final DetectionEngine detectionEngine;
  final ToolCategoryReference catalogueRepository;
  final DateTime Function() clock;

  List<ToolManifest> _manifests = const <ToolManifest>[];
  List<FrameworkManifest> _frameworks = const <FrameworkManifest>[];
  final List<String> _warnings = <String>[];
  final List<String> _errors = <String>[];
  DateTime? _lastScan;

  /// Cached manifests from the last successful load.
  List<ToolManifest> get manifests => _manifests;
  List<FrameworkManifest> get frameworks => _frameworks;
  List<String> get catalogueWarnings => List<String>.unmodifiable(_warnings);
  List<String> get catalogueErrors => List<String>.unmodifiable(_errors);

  ToolManifest? manifestFor(String toolId) {
    for (final manifest in _manifests) {
      if (manifest.id == toolId) return manifest;
    }
    return null;
  }

  FrameworkManifest? frameworkFor(String toolId) {
    for (final framework in _frameworks) {
      if (framework.tool.id == toolId) return framework;
    }
    return null;
  }

  /// Loads (and validates) the bundled catalogue, mirroring manifests into the
  /// database for joins and history labels.
  Future<void> loadCatalogue() async {
    final tools = await manifestLoader.loadToolManifests();
    final frameworkResult = await manifestLoader.loadFrameworkManifests();
    _manifests = tools.manifests;
    _frameworks = frameworkResult.frameworks;
    _warnings
      ..clear()
      ..addAll(tools.warnings)
      ..addAll(frameworkResult.warnings);
    _errors
      ..clear()
      ..addAll(tools.errors)
      ..addAll(frameworkResult.errors);
    if (_manifests.isEmpty) {
      throw CatalogueUnavailableException(_errors);
    }
    database.transaction(() {
      for (final manifest in _manifests) {
        installationRepository.syncManifest(manifest);
      }
    });
    _lastScan = settingsRepository.getDate(SettingKey.lastDetectionAt);
  }

  /// Runs detection for every manifest in the catalogue.
  ///
  /// Detection is read-only, runs sequentially (to avoid spawning 65 processes at
  /// once), and records an activity entry summarising the result.
  Future<CatalogueSnapshot> scanAll({
    void Function(String toolId, int index, int total)? onProgress,
  }) async {
    final historyId = historyRepository.start(
      toolId: 'catalogue',
      toolName: 'Catalogue',
      kind: OperationKind.detect,
      summary: 'Detection scan of all ${_manifests.length} catalogue entries',
    );
    final started = clock();
    var detected = 0;
    try {
      for (var index = 0; index < _manifests.length; index++) {
        final manifest = _manifests[index];
        onProgress?.call(manifest.id, index, _manifests.length);
        final results = await detectionEngine.detect(manifest);
        database.transaction(() {
          final keep = <String>{};
          for (final result in results) {
            final stored = installationRepository.upsert(result.installation);
            keep.add(stored.identityKey);
          }
          installationRepository.pruneMissing(manifest.id, keep);
          if (results.isNotEmpty) {
            // Mark the newest installation active when nothing is active yet.
            final active = installationRepository.activeFor(manifest.id);
            if (active == null) {
              final all = installationRepository.byTool(manifest.id);
              if (all.isNotEmpty) {
                final sorted = all.toList()
                  ..sort((a, b) => compareVersionStrings(b.version, a.version));
                final newest = sorted.first;
                if (newest.id != null) {
                  installationRepository.setActive(
                    manifest.id,
                    newest.id!,
                    currentPathValue: newest.installPath ?? '',
                  );
                }
              }
            }
          }
        });
        if (results.isNotEmpty) detected++;
      }
      _lastScan = started;
      settingsRepository.setDate(SettingKey.lastDetectionAt, started);
      final duration = clock().difference(started);
      historyRepository.finish(
        historyId,
        status: OperationStatus.succeeded,
        summary: 'Detected $detected of ${_manifests.length} entries in '
            '${duration.inMilliseconds} ms',
        metadata: <String, Object?>{
          'detected': detected,
          'total': _manifests.length,
          'durationMs': duration.inMilliseconds,
        },
      );
      return buildSnapshot();
    } on Object catch (error) {
      historyRepository.finish(
        historyId,
        status: OperationStatus.failed,
        errorMessage: '$error',
      );
      rethrow;
    }
  }

  /// Re-detects a single tool.
  Future<List<ToolInstallation>> rescanTool(String toolId) async {
    final manifest = manifestFor(toolId);
    if (manifest == null) return const <ToolInstallation>[];
    final results = await detectionEngine.detect(manifest);
    final stored = <ToolInstallation>[];
    database.transaction(() {
      final keep = <String>{};
      for (final result in results) {
        final installation = installationRepository.upsert(result.installation);
        keep.add(installation.identityKey);
        stored.add(installation);
      }
      installationRepository.pruneMissing(toolId, keep);
    });
    return stored;
  }

  /// Builds a snapshot from the database without running detection.
  CatalogueSnapshot buildSnapshot() {
    final overviews = <ToolOverview>[];
    for (final manifest in _manifests) {
      final installations = installationRepository.byTool(manifest.id);
      final active = installationRepository.activeFor(manifest.id);
      final sorted = installations.toList()
        ..sort((a, b) => compareVersionStrings(b.version, a.version));
      final installedLatest = sorted.isEmpty ? null : sorted.first.version;
      final catalogueVersions = catalogueRepository.versionsFor(manifest.id);
      final latestCatalogue = latestVersion(catalogueVersions);
      final latestKnown = _newest(latestCatalogue, installedLatest);
      final updateAvailable = installedLatest != null &&
          latestCatalogue != null &&
          compareVersionStrings(latestCatalogue, installedLatest) > 0;
      overviews.add(
        ToolOverview(
          toolId: manifest.id,
          name: manifest.name,
          category: manifest.category,
          description: manifest.description,
          isDetected: installations.isNotEmpty,
          installations: installations,
          activeVersion: active?.version ?? installedLatest,
          latestKnownVersion: latestKnown,
          updateAvailable: updateAvailable &&
              (manifest.capabilities.contains('update') ||
                  manifest.capabilities.contains('install')),
          notes: manifest.notes,
        ),
      );
    }
    overviews.sort((a, b) {
      if (a.category != b.category) return a.category.index.compareTo(b.category.index);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return CatalogueSnapshot(
      manifests: _manifests,
      frameworks: _frameworks,
      overviews: overviews,
      lastScan: _lastScan,
      warnings: List<String>.unmodifiable(_warnings),
      errors: List<String>.unmodifiable(_errors),
    );
  }

  String? _newest(String? a, String? b) {
    if (a == null) return b;
    if (b == null) return a;
    return compareVersionStrings(a, b) >= 0 ? a : b;
  }
}

/// Read access to the version catalogue used by [ToolService].
abstract class ToolCategoryReference {
  List<String> versionsFor(String toolId);
}
