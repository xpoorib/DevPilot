/// Scoop adapter (per-user package manager).
library;

import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/process_runner.dart';

import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';

/// Scoop adapter.
class ScoopAdapter extends PackageManagerAdapter {
  ScoopAdapter({required super.processRunner});

  @override
  String get id => 'scoop';

  @override
  String get displayName => 'Scoop';

  @override
  String get executableName => 'scoop';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'(\d+\.\d+\.\d+)';

  @override
  bool get platformSupported => true;

  @override
  bool get typicallyRequiresElevation => false;

  @override
  Set<String> get supportedOperations =>
      <String>{'install', 'uninstall', 'update', 'list', 'search', 'upgrade_all'};

  @override
  List<String> installArguments(String packageId) => <String>['install', packageId];

  @override
  List<String> uninstallArguments(String packageId) => <String>['uninstall', packageId];

  @override
  List<String> upgradeArguments(String? packageId) =>
      packageId == null ? <String>['update', '*'] : <String>['update', packageId];

  @override
  Future<ProviderOperationResult> install(
    String packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      runInstall(packageId, log, onProgress: onProgress, cancellation: cancellation);

  @override
  Future<ProviderOperationResult> uninstall(
    String packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      runUninstall(packageId, log, onProgress: onProgress, cancellation: cancellation);

  @override
  Future<ProviderOperationResult> upgrade(
    String? packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      runUpgrade(packageId, log, onProgress: onProgress, cancellation: cancellation);

  @override
  Future<List<PackageRecord>> listInstalled({Duration? timeout}) async {
    final result = await runReadOnly(
      <String>['list'],
      timeout: timeout ?? const Duration(seconds: 60),
    );
    if (!result.succeeded) return const <PackageRecord>[];
    return parseList(result.stdout);
  }

  @override
  Future<List<PackageRecord>> search(String query, {Duration? timeout}) async {
    final result = await runReadOnly(
      <String>['search', query],
      timeout: timeout ?? const Duration(seconds: 60),
    );
    if (!result.succeeded) return const <PackageRecord>[];
    return parseList(result.stdout, isInstalled: false);
  }

  /// Parses scoop's three-column table (`Name Version Source`).
  static List<PackageRecord> parseList(String output, {bool isInstalled = true}) {
    final records = <PackageRecord>[];
    for (final line in output.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.toLowerCase().startsWith('name')) continue;
      if (RegExp(r'^-+$').hasMatch(trimmed)) continue;
      final columns = trimmed.split(RegExp(r'\s+'));
      if (columns.length < 2) continue;
      records.add(
        PackageRecord(
          name: columns[0],
          id: columns[0],
          version: columns[1],
          source: columns.length > 2 ? columns[2] : null,
          isInstalled: isInstalled,
        ),
      );
    }
    return records;
  }
}
