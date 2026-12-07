/// Windows Package Manager (winget) adapter.
///
/// Uses documented winget CLI flags. `--silent` is deliberately avoided: users
/// must be able to see and accept vendor installers, and DevPilot never performs
/// hidden background installs. `--accept-package-agreements`/`--accept-source-agreements`
/// are only added by an explicit setting the user controls.
library;

import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/process_runner.dart';

import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';

/// winget adapter.
class WingetAdapter extends PackageManagerAdapter {
  WingetAdapter({
    required super.processRunner,
    this.acceptAgreements = false,
  });

  /// When true, winget agreement flags are appended (opt-in setting).
  final bool acceptAgreements;

  @override
  String get id => 'winget';

  @override
  String get displayName => 'Windows Package Manager (winget)';

  @override
  String get executableName => 'winget';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'v?(\d+\.\d+\.\d+)';

  @override
  bool get platformSupported => true;

  @override
  bool get typicallyRequiresElevation => false;

  @override
  Set<String> get supportedOperations =>
      <String>{'install', 'uninstall', 'update', 'list', 'search', 'upgrade_all'};

  List<String> _agreementFlags() => acceptAgreements
      ? <String>['--accept-package-agreements', '--accept-source-agreements']
      : const <String>[];

  @override
  List<String> installArguments(String packageId) => <String>[
        'install',
        '--id',
        packageId,
        '--exact',
        '--source',
        'winget',
        '--disable-interactivity',
        ..._agreementFlags(),
      ];

  @override
  List<String> uninstallArguments(String packageId) => <String>[
        'uninstall',
        '--id',
        packageId,
        '--exact',
        '--disable-interactivity',
        ..._agreementFlags(),
      ];

  @override
  List<String> upgradeArguments(String? packageId) => <String>[
        'upgrade',
        if (packageId != null) ...<String>['--id', packageId, '--exact'],
        '--include-unknown',
        '--disable-interactivity',
        ..._agreementFlags(),
      ];

  @override
  Future<ProviderOperationResult> install(
    String packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      runInstall(
        packageId,
        log,
        onProgress: onProgress,
        cancellation: cancellation,
      );

  @override
  Future<ProviderOperationResult> uninstall(
    String packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      runUninstall(
        packageId,
        log,
        onProgress: onProgress,
        cancellation: cancellation,
      );

  @override
  Future<ProviderOperationResult> upgrade(
    String? packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      runUpgrade(
        packageId,
        log,
        onProgress: onProgress,
        cancellation: cancellation,
      );

  @override
  Future<List<PackageRecord>> listInstalled({Duration? timeout}) async {
    final result = await runReadOnly(
      <String>['list', '--disable-interactivity'],
      timeout: timeout ?? const Duration(seconds: 90),
    );
    if (!result.succeeded) return const <PackageRecord>[];
    return parseTable(result.stdout);
  }

  @override
  Future<List<PackageRecord>> search(String query, {Duration? timeout}) async {
    final result = await runReadOnly(
      <String>['search', query, '--disable-interactivity', '--limit', '20'],
      timeout: timeout ?? const Duration(seconds: 90),
    );
    if (!result.succeeded) return const <PackageRecord>[];
    return parseTable(result.stdout, isInstalled: false);
  }

  /// Parses winget's fixed-width table output.
  ///
  /// winget prints a header, a dashed separator and rows whose last three
  /// columns are Id, Version, Available (and Source when present). Because names
  /// can contain spaces we split on runs of two or more spaces.
  static List<PackageRecord> parseTable(String output, {bool isInstalled = true}) {
    final records = <PackageRecord>[];
    final lines = output.split(RegExp(r'\r?\n'));
    var inTable = false;
    for (final line in lines) {
      final trimmed = line.trimRight();
      if (trimmed.isEmpty) continue;
      if (!inTable) {
        if (trimmed.toLowerCase().startsWith('name') &&
            trimmed.toLowerCase().contains('id')) {
          inTable = true;
        }
        continue;
      }
      if (RegExp(r'^[-\s]+$').hasMatch(trimmed)) continue;
      final columns = trimmed.split(RegExp(r'\s{2,}')).map((c) => c.trim()).toList();
      if (columns.length < 3) continue;
      if (columns.first.toLowerCase() == 'name') continue;
      final name = columns[0];
      final packageId = columns[1];
      final version = columns.length > 2 ? columns[2] : null;
      final available = columns.length > 3 ? columns[3] : null;
      final source = columns.length > 4 ? columns[4] : null;
      records.add(
        PackageRecord(
          name: name,
          id: packageId,
          version: version,
          availableVersion: available,
          source: source,
          isInstalled: isInstalled,
        ),
      );
    }
    return records;
  }
}
