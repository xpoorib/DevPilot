/// Riverpod providers for the application.
///
/// A single override point (`containerProvider`) lets tests swap the whole
/// dependency graph. Feature providers compose services from the container and
/// expose immutable UI state.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/dependency_container.dart';
import 'package:devpilot/app/navigation.dart';
import 'package:devpilot/core/database/history_repository.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/models/diagnostics.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/project_profile.dart';
import 'package:devpilot/core/services/system_environment_service.dart';
import 'package:devpilot/core/services/tool_service.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// The composition root. Override in tests with a prepared container.
final containerProvider = Provider<DependencyContainer>((ref) {
  throw UnimplementedError('containerProvider must be overridden at startup.');
});

/// Which section is selected in the sidebar.
final selectedSectionProvider = StateProvider<AppSection>((ref) => AppSection.dashboard);

/// Free-text search used by the dashboard and lists.
final searchQueryProvider = StateProvider<String>((ref) => '');

/// A tool id selected elsewhere (dashboard, diagnostics) that the destination
/// list should reveal and highlight on its next build.
final pendingToolSelectionProvider = StateProvider<String?>((ref) => null);

// ---------------------------------------------------------------------------
// Theme and settings
// ---------------------------------------------------------------------------

/// Persisted UI settings.
class UiSettings {
  const UiSettings({
    required this.themeMode,
    required this.density,
    required this.reduceMotion,
  });

  final ThemeMode themeMode;
  final UiDensity density;
  final bool reduceMotion;

  UiSettings copyWith({ThemeMode? themeMode, UiDensity? density, bool? reduceMotion}) =>
      UiSettings(
        themeMode: themeMode ?? this.themeMode,
        density: density ?? this.density,
        reduceMotion: reduceMotion ?? this.reduceMotion,
      );
}

/// Settings notifier backed by SQLite.
class UiSettingsNotifier extends StateNotifier<UiSettings> {
  UiSettingsNotifier(this._repository)
      : super(
          UiSettings(
            themeMode: _parseTheme(_repository.getString(SettingKey.themeMode)),
            density: UiDensity.fromId(_repository.getString(SettingKey.density)),
            reduceMotion: _repository.getBool(SettingKey.reduceMotion),
          ),
        );

  final SettingsRepository _repository;

  static ThemeMode _parseTheme(String value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.dark;
    }
  }

  void setThemeMode(ThemeMode mode) {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    _repository.setString(SettingKey.themeMode, value);
    state = state.copyWith(themeMode: mode);
  }

  void setDensity(UiDensity density) {
    _repository.setString(SettingKey.density, density.id);
    state = state.copyWith(density: density);
  }

  void setReduceMotion(bool value) {
    _repository.setBool(SettingKey.reduceMotion, value);
    state = state.copyWith(reduceMotion: value);
  }
}

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return ref.watch(containerProvider).settingsRepository;
});

final uiSettingsProvider =
    StateNotifierProvider<UiSettingsNotifier, UiSettings>((ref) {
  final container = ref.watch(containerProvider);
  return UiSettingsNotifier(container.settingsRepository);
});


/// ThemeData built from the persisted settings.
final themeProvider = Provider<ThemeData>((ref) {
  final settings = ref.watch(uiSettingsProvider);
  final mode = settings.themeMode;
  final brightness = switch (mode) {
    ThemeMode.light => Brightness.light,
    ThemeMode.dark => Brightness.dark,
    ThemeMode.system => WidgetsBinding.instance.platformDispatcher.platformBrightness,
  };
  return brightness == Brightness.light
      ? AppTheme.light(density: settings.density)
      : AppTheme.dark(density: settings.density);
});

// ---------------------------------------------------------------------------
// Catalogue state
// ---------------------------------------------------------------------------

/// Snapshot plus scan status for the tool catalogue.
class CatalogueState {
  const CatalogueState({
    required this.snapshot,
    this.isScanning = false,
    this.scanProgress = 0,
    this.scanningToolId,
    this.error,
  });

  final CatalogueSnapshot snapshot;
  final bool isScanning;
  final double scanProgress;
  final String? scanningToolId;
  final String? error;

  CatalogueState copyWith({
    CatalogueSnapshot? snapshot,
    bool? isScanning,
    double? scanProgress,
    String? scanningToolId,
    String? error,
    bool clearError = false,
  }) {
    return CatalogueState(
      snapshot: snapshot ?? this.snapshot,
      isScanning: isScanning ?? this.isScanning,
      scanProgress: scanProgress ?? this.scanProgress,
      scanningToolId: scanningToolId ?? this.scanningToolId,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Loads the catalogue and coordinates scans.
class CatalogueNotifier extends StateNotifier<CatalogueState> {
  CatalogueNotifier(this._toolService)
      : super(CatalogueState(snapshot: _toolService.buildSnapshot()));

  final ToolService _toolService;

  /// Re-builds the snapshot from the database.
  void refresh() {
    state = state.copyWith(snapshot: _toolService.buildSnapshot(), clearError: true);
  }

  /// Runs a full detection scan.
  Future<void> scanAll() async {
    if (state.isScanning) return;
    state = state.copyWith(
      isScanning: true,
      scanProgress: 0,
      scanningToolId: null,
      clearError: true,
    );
    try {
      final snapshot = await _toolService.scanAll(
        onProgress: (toolId, index, total) {
          if (!mounted) return;
          state = state.copyWith(
            scanningToolId: toolId,
            scanProgress: total == 0 ? 0 : index / total,
          );
        },
      );
      if (!mounted) return;
      state = state.copyWith(
        snapshot: snapshot,
        isScanning: false,
        scanProgress: 1,
        scanningToolId: null,
      );
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        isScanning: false,
        error: '$error',
      );
    }
  }

  /// Re-scans a single tool and refreshes.
  Future<void> rescanTool(String toolId) async {
    await _toolService.rescanTool(toolId);
    refresh();
  }
}

final catalogueProvider =
    StateNotifierProvider<CatalogueNotifier, CatalogueState>((ref) {
  final container = ref.watch(containerProvider);
  return CatalogueNotifier(container.toolService);
});

/// Overviews filtered by [query] across name, id, description and tags.
List<ToolOverview> filterOverviews(
  List<ToolOverview> overviews,
  String query, {
  List<String> Function(String toolId)? tagsFor,
}) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return overviews;
  return overviews.where((overview) {
    if (overview.name.toLowerCase().contains(normalized)) return true;
    if (overview.toolId.contains(normalized)) return true;
    if (overview.description.toLowerCase().contains(normalized)) return true;
    final tags = tagsFor?.call(overview.toolId) ?? const <String>[];
    return tags.any((tag) => tag.contains(normalized));
  }).toList(growable: false);
}

// ---------------------------------------------------------------------------
// Installation history and activity
// ---------------------------------------------------------------------------

final historyProvider = FutureProvider.autoDispose<List<InstallationHistoryEntry>>((ref) async {
  final container = ref.watch(containerProvider);
  return container.historyRepository.recent(limit: 60);
});

/// Activity log query parameters.
class ActivityQuery {
  const ActivityQuery({this.level, this.category, this.search});

  final LogLevel? level;
  final LogCategory? category;
  final String? search;
}

final activityCategoryFilter = StateProvider<LogCategory?>((ref) => null);
final activityLevelFilter = StateProvider<LogLevel?>((ref) => null);
final activitySearch = StateProvider<String>((ref) => '');

final activityProvider = FutureProvider.autoDispose<List<ActivityLogEntry>>((ref) async {
  final container = ref.watch(containerProvider);
  final level = ref.watch(activityLevelFilter);
  final category = ref.watch(activityCategoryFilter);
  final search = ref.watch(activitySearch);
  return container.activityLogRepository.query(
    limit: 400,
    minimumLevel: level,
    category: category,
    search: search,
  );
});

// ---------------------------------------------------------------------------
// Downloads
// ---------------------------------------------------------------------------

final downloadJobsProvider = StreamProvider<List<DownloadJob>>((ref) {
  final container = ref.watch(containerProvider);
  return container.downloadQueue.updates;
}, name: 'downloadJobsProvider');

final downloadQueueServiceProvider = Provider((ref) {
  final container = ref.watch(containerProvider);
  return container.downloadQueue;
});

// ---------------------------------------------------------------------------
// Environment variables
// ---------------------------------------------------------------------------

/// State for the environment screen.
class EnvironmentState {
  const EnvironmentState({
    required this.scope,
    required this.variables,
    required this.pathAnalysis,
    this.isElevated = false,
    this.loading = false,
    this.error,
    this.search = '',
  });

  final EnvironmentScope scope;
  final Map<String, String> variables;
  final PathAnalysis? pathAnalysis;
  final bool isElevated;
  final bool loading;
  final String? error;
  final String search;

  EnvironmentState copyWith({
    EnvironmentScope? scope,
    Map<String, String>? variables,
    PathAnalysis? pathAnalysis,
    bool? isElevated,
    bool? loading,
    String? error,
    String? search,
    bool clearError = false,
  }) =>
      EnvironmentState(
        scope: scope ?? this.scope,
        variables: variables ?? this.variables,
        pathAnalysis: pathAnalysis ?? this.pathAnalysis,
        isElevated: isElevated ?? this.isElevated,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        search: search ?? this.search,
      );
}

/// Loads and mutates environment variables through the safe backend.
class EnvironmentNotifier extends StateNotifier<EnvironmentState> {
  EnvironmentNotifier(this._service)
      : super(
          const EnvironmentState(
            scope: EnvironmentScope.user,
            variables: <String, String>{},
            pathAnalysis: null,
            loading: true,
          ),
        );

  final SystemEnvironmentService _service;

  bool get supportsMutation => _service.supportsMutation;
  String get backendLabel => _service.backendLabel;

  Future<void> load({EnvironmentScope? scope}) async {
    final target = scope ?? state.scope;
    state = state.copyWith(loading: true, scope: target, clearError: true);
    try {
      final variables = await _service.enumerate(target);
      final analysis = await _service.analysePath(target);
      final elevated = await _service.isElevated();
      if (!mounted) return;
      state = state.copyWith(
        variables: variables,
        pathAnalysis: analysis,
        isElevated: elevated,
        loading: false,
      );
    } on Object catch (error) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: '$error');
    }
  }

  void setSearch(String value) => state = state.copyWith(search: value);

  /// Re-reads the current scope from the platform backend.
  Future<void> reload() => load();

}

final environmentProvider =
    StateNotifierProvider<EnvironmentNotifier, EnvironmentState>((ref) {
  final container = ref.watch(containerProvider);
  return EnvironmentNotifier(container.environment);
});

final environmentServiceProvider = Provider<SystemEnvironmentService>((ref) {
  return ref.watch(containerProvider).environment;
});

final pathManagerProvider = Provider((ref) => ref.watch(containerProvider).pathManager);

final backupRepositoryProvider = Provider<EnvironmentBackupRepository>((ref) {
  return ref.watch(containerProvider).backupRepository;
});

final backupsProvider = FutureProvider.autoDispose<List<EnvironmentBackup>>((ref) async {
  final repository = ref.watch(backupRepositoryProvider);
  return repository.recent(limit: 40);
});

// ---------------------------------------------------------------------------
// Profiles
// ---------------------------------------------------------------------------

final profilesProvider = FutureProvider.autoDispose<List<ProjectProfile>>((ref) async {
  final container = ref.watch(containerProvider);
  return container.profileService.all();
});

// ---------------------------------------------------------------------------
// Diagnostics
// ---------------------------------------------------------------------------

/// Runs diagnostics and caches the latest report.
class DiagnosticsNotifier extends StateNotifier<AsyncValue<DiagnosticsReport>> {
  DiagnosticsNotifier(this._run) : super(const AsyncValue<DiagnosticsReport>.loading());

  final Future<DiagnosticsReport> Function() _run;

  /// Re-runs the diagnostics checks, showing the loading state again.
  Future<void> refresh() => run();

  Future<void> run() async {
    state = const AsyncValue<DiagnosticsReport>.loading();
    try {
      final report = await _run();
      if (!mounted) return;
      state = AsyncValue<DiagnosticsReport>.data(report);
    } on Object catch (error, stack) {
      if (!mounted) return;
      state = AsyncValue<DiagnosticsReport>.error(error, stack);
    }
  }
}

final diagnosticsProvider =
    StateNotifierProvider<DiagnosticsNotifier, AsyncValue<DiagnosticsReport>>((ref) {
  final container = ref.watch(containerProvider);
  final notifier = DiagnosticsNotifier(() async {
    final managed = container.installationRepository.managedOnly();
    return container.diagnosticsService.run(managedInstallations: managed);
  });
  unawaited(notifier.run());
  return notifier;
});

// ---------------------------------------------------------------------------
// Package managers
// ---------------------------------------------------------------------------

final packageManagerAvailabilityProvider =
    FutureProvider.autoDispose<List<PackageManagerAvailabilityView>>((ref) async {
  final container = ref.watch(containerProvider);
  final availability = await container.registry.probeAll();
  return availability
      .map(
        (a) => PackageManagerAvailabilityView(
          id: a.id,
          name: a.name,
          available: a.available,
          version: a.version,
          executablePath: a.executablePath,
          reason: a.reason,
          requiresElevation: a.requiresElevation,
          platformSupported: a.platformSupported,
          operations: container.registry.byId(a.id)?.supportedOperations.toList() ?? const <String>[],
        ),
      )
      .toList(growable: false);
});

/// View model for the package-manager list.
class PackageManagerAvailabilityView {
  const PackageManagerAvailabilityView({
    required this.id,
    required this.name,
    required this.available,
    required this.operations,
    this.version,
    this.executablePath,
    this.reason,
    this.requiresElevation = false,
    this.platformSupported = true,
  });

  final String id;
  final String name;
  final bool available;
  final String? version;
  final String? executablePath;
  final String? reason;
  final bool requiresElevation;
  final bool platformSupported;
  final List<String> operations;
}

// ---------------------------------------------------------------------------
// System summary
// ---------------------------------------------------------------------------

final systemSummaryProvider = FutureProvider.autoDispose<SystemSummary>((ref) async {
  final container = ref.watch(containerProvider);
  final userVariables = await container.environment.enumerate(EnvironmentScope.user);
  final pathAnalysis = await container.environment.analysePath(EnvironmentScope.user);
  return SystemSummary(
    operatingSystem: container.isWindows ? 'Windows' : 'Linux/macOS (development)',
    osVersion: PlatformInfo.osVersion,
    architecture: PlatformInfo.architecture,
    hostname: PlatformInfo.hostname,
    userName: PlatformInfo.userName,
    pathEntryCount: pathAnalysis.entries.length,
    duplicatePathCount: pathAnalysis.duplicateCount,
    missingPathCount: pathAnalysis.missingCount,
    userVariableCount: userVariables.length,
    systemVariableCount: 0,
    devPilotRoot: container.rootPath,
  );
});

/// Thin Platform wrapper (kept separate so tests can fake it).
class PlatformInfo {
  PlatformInfo._();

  static String get osVersion {
    // `Platform.operatingSystemVersion` is a human-readable string on all hosts.
    return _clean(Platform.operatingSystemVersion);
  }

  static String get architecture => _mapArchitecture(Platform.version);
  static String get hostname => Platform.localHostname;
  static String get userName =>
      Platform.environment['USERNAME'] ?? Platform.environment['USER'] ?? 'developer';

  static String _mapArchitecture(String version) {
    if (version.contains('arm64') || version.contains('aarch64')) return 'arm64';
    if (version.contains('x64') || version.contains('x86_64')) return 'x64';
    return 'x64';
  }

  static String _clean(String value) {
    // Keep only the first line and trim build metadata noise.
    final firstLine = value.split('\n').first.trim();
    return firstLine.length > 90 ? '${firstLine.substring(0, 90)}…' : firstLine;
  }
}
