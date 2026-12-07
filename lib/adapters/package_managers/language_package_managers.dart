/// Adapters for ecosystem package managers (npm, pnpm, yarn, pip, uv, poetry,
/// composer, cargo, nuget, maven, gradle).
///
/// These managers install *project* dependencies or globals within their own
/// ecosystem. DevPilot exposes read-only inspection where an operation would
/// mutate a developer's project without their explicit command.
library;

import 'dart:io';

import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/process_runner.dart';

import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';

/// Shared implementation for CLI package managers with a table-ish output.
abstract class EcoPackageManagerAdapter extends PackageManagerAdapter {
  EcoPackageManagerAdapter({required super.processRunner});

  @override
  bool get platformSupported => true;

  @override
  bool get typicallyRequiresElevation => false;

  @override
  List<String> get listArguments;

  @override
  Set<String> get supportedOperations => <String>{'install', 'uninstall', 'update', 'list'};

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
      listArguments,
      timeout: timeout ?? const Duration(seconds: 60),
    );
    if (!result.succeeded) return const <PackageRecord>[];
    return parseInstalled(result.stdout);
  }

  @override
  Future<List<PackageRecord>> search(String query, {Duration? timeout}) async {
    return const <PackageRecord>[];
  }

  /// Parses ecosystem-specific output.
  List<PackageRecord> parseInstalled(String output) => const <PackageRecord>[];

  @override
  String? get versionPattern => r'(\d+\.\d+\.\d+)';
}

/// npm adapter.
class NpmAdapter extends EcoPackageManagerAdapter {
  NpmAdapter({required super.processRunner});

  @override
  String get id => 'npm';

  @override
  String get displayName => 'npm';

  @override
  String get executableName => 'npm';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  List<String> get listArguments => <String>['list', '--global', '--depth=0', '--json'];

  @override
  List<String> installArguments(String packageId) =>
      <String>['install', '--global', packageId];

  @override
  List<String> uninstallArguments(String packageId) =>
      <String>['uninstall', '--global', packageId];

  @override
  List<String> upgradeArguments(String? packageId) => packageId == null
      ? <String>['update', '--global']
      : <String>['install', '--global', '$packageId@latest'];

  @override
  List<PackageRecord> parseInstalled(String output) {
    final records = <PackageRecord>[];
    // npm --json emits an object with "dependencies": {name: {version: ...}}.
    final match = RegExp(r'"([@\w./-]+)"\s*:\s*\{\s*"version"\s*:\s*"([^"]+)"');
    for (final m in match.allMatches(output)) {
      records.add(
        PackageRecord(
          name: m.group(1)!,
          id: m.group(1),
          version: m.group(2),
        ),
      );
    }
    return records;
  }
}

/// pnpm adapter.
class PnpmAdapter extends EcoPackageManagerAdapter {
  PnpmAdapter({required super.processRunner});

  @override
  String get id => 'pnpm';

  @override
  String get displayName => 'pnpm';

  @override
  String get executableName => 'pnpm';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  List<String> get listArguments => <String>['list', '--global', '--depth=0', '--json'];

  @override
  List<String> installArguments(String packageId) =>
      <String>['add', '--global', packageId];

  @override
  List<String> uninstallArguments(String packageId) =>
      <String>['remove', '--global', packageId];

  @override
  List<String> upgradeArguments(String? packageId) => packageId == null
      ? <String>['update', '--global']
      : <String>['update', '--global', packageId];

  @override
  List<PackageRecord> parseInstalled(String output) => NpmAdapter(processRunner: processRunner)
      .parseInstalled(output);
}

/// Yarn (classic) adapter.
class YarnAdapter extends EcoPackageManagerAdapter {
  YarnAdapter({required super.processRunner});

  @override
  String get id => 'yarn';

  @override
  String get displayName => 'Yarn';

  @override
  String get executableName => 'yarn';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  List<String> get listArguments => <String>['global', 'list'];

  @override
  List<String> installArguments(String packageId) =>
      <String>['global', 'add', packageId];

  @override
  List<String> uninstallArguments(String packageId) =>
      <String>['global', 'remove', packageId];

  @override
  List<String> upgradeArguments(String? packageId) => packageId == null
      ? <String>['global', 'upgrade']
      : <String>['global', 'upgrade', packageId];

  @override
  List<PackageRecord> parseInstalled(String output) {
    final records = <PackageRecord>[];
    final match = RegExp(r'info "([@\w./-]+)@([^"]+)" has binaries');
    for (final m in match.allMatches(output)) {
      records.add(PackageRecord(name: m.group(1)!, id: m.group(1), version: m.group(2)));
    }
    return records;
  }
}

/// pip adapter. Installs are always scoped with `--user` or into a virtualenv.
class PipAdapter extends EcoPackageManagerAdapter {
  PipAdapter({required super.processRunner});

  @override
  String get id => 'pip';

  @override
  String get displayName => 'pip';

  @override
  String get executableName => 'pip';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'pip\s+(\d+\.\d+(?:\.\d+)?)';

  @override
  List<String> get listArguments => <String>['list', '--format=json'];

  @override
  List<String> installArguments(String packageId) =>
      <String>['install', '--user', packageId];

  @override
  List<String> uninstallArguments(String packageId) =>
      <String>['uninstall', '--yes', packageId];

  @override
  List<String> upgradeArguments(String? packageId) => packageId == null
      ? <String>['list', '--outdated', '--format=json']
      : <String>['install', '--user', '--upgrade', packageId];

  @override
  List<PackageRecord> parseInstalled(String output) {
    final records = <PackageRecord>[];
    final match = RegExp(r'"name"\s*:\s*"([^"]+)"\s*,\s*"version"\s*:\s*"([^"]+)"');
    for (final m in match.allMatches(output)) {
      records.add(PackageRecord(name: m.group(1)!, id: m.group(1), version: m.group(2)));
    }
    return records;
  }
}

/// uv adapter.
class UvAdapter extends EcoPackageManagerAdapter {
  UvAdapter({required super.processRunner});

  @override
  String get id => 'uv';

  @override
  String get displayName => 'uv';

  @override
  String get executableName => 'uv';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'uv\s+(\d+\.\d+\.\d+)';

  @override
  List<String> get listArguments => <String>['pip', 'list', '--format=json'];

  @override
  List<String> installArguments(String packageId) =>
      <String>['tool', 'install', packageId];

  @override
  List<String> uninstallArguments(String packageId) =>
      <String>['tool', 'uninstall', packageId];

  @override
  List<String> upgradeArguments(String? packageId) =>
      packageId == null ? <String>['tool', 'upgrade', '--all'] : <String>['tool', 'upgrade', packageId];

  @override
  List<PackageRecord> parseInstalled(String output) =>
      PipAdapter(processRunner: processRunner).parseInstalled(output);
}

/// Poetry adapter (project-scoped operations are read-only by default).
class PoetryAdapter extends EcoPackageManagerAdapter {
  PoetryAdapter({required super.processRunner});

  @override
  String get id => 'poetry';

  @override
  String get displayName => 'Poetry';

  @override
  String get executableName => 'poetry';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'Poetry(?: \(version\))?\s+(\d+\.\d+\.\d+)';

  @override
  List<String> get listArguments => <String>['self', 'show'];

  @override
  List<String> installArguments(String packageId) =>
      <String>['self', 'add', packageId];

  @override
  List<String> uninstallArguments(String packageId) =>
      <String>['self', 'remove', packageId];

  @override
  List<String> upgradeArguments(String? packageId) => const <String>['self', 'update'];
}

/// Composer adapter. Composer projects are mutated only in a project context,
/// so DevPilot restricts global installs to self-update.
class ComposerAdapter extends EcoPackageManagerAdapter {
  ComposerAdapter({required super.processRunner});

  @override
  String get id => 'composer';

  @override
  String get displayName => 'Composer';

  @override
  String get executableName => 'composer';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'Composer version\s+(\d+\.\d+\.\d+)';

  @override
  List<String> get listArguments => <String>['global', 'show'];

  @override
  Set<String> get supportedOperations => <String>{'update', 'list'};

  @override
  List<String> installArguments(String packageId) =>
      <String>['global', 'require', packageId];

  @override
  List<String> uninstallArguments(String packageId) =>
      <String>['global', 'remove', packageId];

  @override
  List<String> upgradeArguments(String? packageId) => const <String>['self-update'];
}

/// Cargo adapter (installed binaries via `cargo install`).
class CargoAdapter extends EcoPackageManagerAdapter {
  CargoAdapter({required super.processRunner});

  @override
  String get id => 'cargo';

  @override
  String get displayName => 'Cargo';

  @override
  String get executableName => 'cargo';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'cargo\s+(\d+\.\d+\.\d+)';

  @override
  List<String> get listArguments => <String>['install', '--list'];

  @override
  List<String> installArguments(String packageId) => <String>['install', packageId];

  @override
  List<String> uninstallArguments(String packageId) => <String>['uninstall', packageId];

  @override
  List<String> upgradeArguments(String? packageId) => packageId == null
      ? <String>['install-update', '--all']
      : <String>['install', packageId];

  @override
  List<PackageRecord> parseInstalled(String output) {
    final records = <PackageRecord>[];
    final heading = RegExp(r'^(\S+)\s+v([\d.]+):');
    for (final line in output.split(RegExp(r'\r?\n'))) {
      final m = heading.firstMatch(line.trim());
      if (m != null) {
        records.add(PackageRecord(name: m.group(1)!, id: m.group(1), version: m.group(2)));
      }
    }
    return records;
  }
}

/// NuGet adapter (read-only; installs are driven through the .NET SDK).
class NugetAdapter extends EcoPackageManagerAdapter {
  NugetAdapter({required super.processRunner});

  @override
  String get id => 'nuget';

  @override
  String get displayName => 'NuGet';

  @override
  String get executableName => 'nuget';

  @override
  List<String> get versionArguments => <String>['help'];

  @override
  String? get versionPattern => r'NuGet Version:\s*(\d+\.\d+\.\d+)';

  @override
  List<String> get listArguments => <String>['sources', 'list'];

  @override
  Set<String> get supportedOperations => <String>{'list'};

  @override
  List<String> installArguments(String packageId) => <String>['install', packageId];

  @override
  List<String> uninstallArguments(String packageId) => <String>['delete', packageId];

  @override
  List<String> upgradeArguments(String? packageId) => <String>['update', 'self'];
}

/// Maven adapter (read-only inspection; builds use project poms).
class MavenAdapter extends EcoPackageManagerAdapter {
  MavenAdapter({required super.processRunner});

  @override
  String get id => 'maven';

  @override
  String get displayName => 'Apache Maven';

  @override
  String get executableName => 'mvn';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'Apache Maven\s+(\d+\.\d+\.\d+)';

  @override
  List<String> get listArguments => <String>['--version'];

  @override
  Set<String> get supportedOperations => <String>{'list'};

  @override
  List<String> installArguments(String packageId) => <String>['dependency:get', packageId];

  @override
  List<String> uninstallArguments(String packageId) => const <String>[];

  @override
  List<String> upgradeArguments(String? packageId) => const <String>[];
}

/// Gradle adapter (read-only inspection; builds use the wrapper).
class GradleAdapter extends EcoPackageManagerAdapter {
  GradleAdapter({required super.processRunner});

  @override
  String get id => 'gradle';

  @override
  String get displayName => 'Gradle';

  @override
  String get executableName => 'gradle';

  @override
  List<String> get versionArguments => <String>['--version'];

  @override
  String? get versionPattern => r'Gradle\s+(\d+\.\d+(?:\.\d+)?)';

  @override
  List<String> get listArguments => <String>['--version'];

  @override
  Set<String> get supportedOperations => <String>{'list'};

  @override
  List<String> installArguments(String packageId) => const <String>[];

  @override
  List<String> uninstallArguments(String packageId) => const <String>[];

  @override
  List<String> upgradeArguments(String? packageId) => const <String>[];
}
