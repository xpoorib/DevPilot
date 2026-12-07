/// Chocolatey adapter.
///
/// Chocolatey installs are machine-wide by default and typically require
/// elevation. DevPilot surfaces that requirement in the UI and relies on the
/// raised session rather than silently escalating.
library;

import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/process_runner.dart';

import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';

/// Chocolatey adapter.
class ChocolateyAdapter extends PackageManagerAdapter {
  ChocolateyAdapter({required super.processRunner});

  @override
  String get id => 'chocolatey';

  @override
  String get displayName => 'Chocolatey';

  @override
  String get executableName => 'choco';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'(\d+\.\d+\.\d+)';

  @override
  bool get platformSupported => true;

  @override
  bool get typicallyRequiresElevation => true;

  @override
  Set<String> get supportedOperations =>
      <String>{'install', 'uninstall', 'update', 'list', 'search', 'upgrade_all'};

  @override
  List<String> installArguments(String packageId) => <String>[
        'install',
        packageId,
        '--yes',
        '--no-progress',
        '--limit-output',
      ];

  @override
  List<String> uninstallArguments(String packageId) => <String>[
        'uninstall',
        packageId,
        '--yes',
        '--no-progress',
        '--limit-output',
      ];

  @override
  List<String> upgradeArguments(String? packageId) => <String>[
        'upgrade',
        if (packageId != null) packageId else 'all',
        '--yes',
        '--no-progress',
        '--limit-output',
      ];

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
      <String>['list', '--limit-output'],
      timeout: timeout ?? const Duration(seconds: 90),
    );
    if (!result.succeeded) return const <PackageRecord>[];
    return parseLimitOutput(result.stdout);
  }

  @override
  Future<List<PackageRecord>> search(String query, {Duration? timeout}) async {
    final result = await runReadOnly(
      <String>['search', query, '--limit-output'],
      timeout: timeout ?? const Duration(seconds: 90),
    );
    if (!result.succeeded) return const <PackageRecord>[];
    return parseLimitOutput(result.stdout, isInstalled: false);
  }

  /// Parses `--limit-output` rows: `id|version`.
  static List<PackageRecord> parseLimitOutput(String output, {bool isInstalled = true}) {
    final records = <PackageRecord>[];
    for (final line in output.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split('|');
      if (parts.length < 2) continue;
      final packageId = parts[0].trim();
      if (packageId.toLowerCase() == 'chocolatey' && parts[1].trim().isEmpty) continue;
      records.add(
        PackageRecord(
          name: packageId,
          id: packageId,
          version: parts[1].trim(),
          isInstalled: isInstalled,
        ),
      );
    }
    return records;
  }
}
