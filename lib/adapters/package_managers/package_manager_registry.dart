/// Registry of package-manager adapters with cached availability probes.
///
/// DevPilot never assumes a package manager exists: availability is probed on
/// demand, cached briefly, and surfaced with the exact reason when missing.
library;

import 'package:devpilot/core/services/process_runner.dart';

import 'package:devpilot/adapters/package_managers/chocolatey_adapter.dart';
import 'package:devpilot/adapters/package_managers/language_package_managers.dart';
import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';
import 'package:devpilot/adapters/package_managers/scoop_adapter.dart';
import 'package:devpilot/adapters/package_managers/winget_adapter.dart';

/// Creates, probes and caches package-manager adapters.
class PackageManagerRegistry {
  PackageManagerRegistry({
    required this.processRunner,
    this.cacheTtl = const Duration(minutes: 10),
    this.wingetAcceptAgreements = false,
  }) {
    _adapters = <String, PackageManagerAdapter>{
      for (final adapter in _buildAdapters()) adapter.id: adapter,
    };
  }

  final ProcessRunner processRunner;
  final Duration cacheTtl;
  final bool wingetAcceptAgreements;

  late final Map<String, PackageManagerAdapter> _adapters;
  final Map<String, PackageManagerAvailability> _cache = <String, PackageManagerAvailability>{};
  final Map<String, DateTime> _cacheTime = <String, DateTime>{};

  List<PackageManagerAdapter> _buildAdapters() => <PackageManagerAdapter>[
        WingetAdapter(
          processRunner: processRunner,
          acceptAgreements: wingetAcceptAgreements,
        ),
        ChocolateyAdapter(processRunner: processRunner),
        ScoopAdapter(processRunner: processRunner),
        NpmAdapter(processRunner: processRunner),
        PnpmAdapter(processRunner: processRunner),
        YarnAdapter(processRunner: processRunner),
        PipAdapter(processRunner: processRunner),
        UvAdapter(processRunner: processRunner),
        PoetryAdapter(processRunner: processRunner),
        ComposerAdapter(processRunner: processRunner),
        CargoAdapter(processRunner: processRunner),
        NugetAdapter(processRunner: processRunner),
        MavenAdapter(processRunner: processRunner),
        GradleAdapter(processRunner: processRunner),
      ];

  /// All adapters, by id.
  Map<String, PackageManagerAdapter> get adapters => Map<String, PackageManagerAdapter>.unmodifiable(_adapters);

  PackageManagerAdapter? byId(String id) => _adapters[id];

  /// Looks up the adapter that owns a manifest provider kind.
  PackageManagerAdapter? forProviderKind(String kind) {
    switch (kind) {
      case 'winget':
        return _adapters['winget'];
      case 'chocolatey':
        return _adapters['chocolatey'];
      case 'scoop':
        return _adapters['scoop'];
      default:
        return null;
    }
  }

  /// Probes every adapter (in parallel) and returns availability records.
  Future<List<PackageManagerAvailability>> probeAll({bool force = false}) async {
    final results = await Future.wait<PackageManagerAvailability>(
      _adapters.keys.map((id) => probe(id, force: force)),
    );
    return results;
  }

  /// Probes a single adapter with caching.
  Future<PackageManagerAvailability> probe(String id, {bool force = false}) async {
    final adapter = _adapters[id];
    if (adapter == null) {
      return PackageManagerAvailability(
        id: id,
        name: id,
        available: false,
        reason: 'Unknown package manager.',
        platformSupported: false,
      );
    }
    if (!force) {
      final cached = _cache[id];
      final cachedAt = _cacheTime[id];
      if (cached != null && cachedAt != null && DateTime.now().difference(cachedAt) < cacheTtl) {
        return cached;
      }
    }
    final availability = await adapter.probe();
    _cache[id] = availability;
    _cacheTime[id] = DateTime.now();
    return availability;
  }

  /// Clears cached availability (after installing a manager).
  void invalidate([String? id]) {
    if (id == null) {
      _cache.clear();
      _cacheTime.clear();
    } else {
      _cache.remove(id);
      _cacheTime.remove(id);
    }
    processRunner.invalidateWhichCache();
  }
}
