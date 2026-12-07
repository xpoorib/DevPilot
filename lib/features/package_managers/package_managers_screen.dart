/// Package-manager integration screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// Lists every supported package manager with real availability.
class PackageManagersScreen extends ConsumerStatefulWidget {
  const PackageManagersScreen({super.key});

  @override
  ConsumerState<PackageManagersScreen> createState() => _PackageManagersScreenState();
}

class _PackageManagersScreenState extends ConsumerState<PackageManagersScreen> {
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final availability = ref.watch(packageManagerAvailabilityProvider);

    return availability.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Text('Could not probe package managers: $error', style: theme.textTheme.bodyMedium),
      ),
      data: (managers) {
        final selected = managers.where((m) => m.id == _selectedId).toList();
        final current = selected.isEmpty ? (managers.isEmpty ? null : managers.first) : selected.first;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 16, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Package managers',
                          style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Availability is probed on this machine — DevPilot never assumes a '
                          'manager is installed. Operations stream into the operation log and '
                          'are always verified afterwards.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(24, 4, 16, 24),
                      itemCount: managers.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final manager = managers[index];
                        return SurfaceCard(
                          hoverable: true,
                          selected: manager.id == current?.id,
                          onTap: () => setState(() => _selectedId = manager.id),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: manager.available
                                      ? colors.successSurface
                                      : colors.surfaceOverlay,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(color: colors.border),
                                ),
                                child: Icon(
                                  _iconFor(manager.id),
                                  size: 17,
                                  color: manager.available ? colors.success : colors.textMuted,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: Text(
                                            manager.name,
                                            style: theme.textTheme.titleMedium
                                                ?.copyWith(fontSize: 14),
                                          ),
                                        ),
                                        StatusBadge(
                                          label: manager.available ? 'available' : 'not found',
                                          tone: manager.available
                                              ? BadgeTone.success
                                              : BadgeTone.neutral,
                                          dense: true,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      manager.available
                                          ? 'v${manager.version ?? 'unknown'} · ${manager.operations.join(' · ')}'
                                          : (manager.reason ?? 'Not available'),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Container(width: 1, color: colors.border),
            Expanded(
              flex: 6,
              child: current == null
                  ? const SizedBox.shrink()
                  : PackageManagerDetail(manager: current),
            ),
          ],
        );
      },
    );
  }

  IconData _iconFor(String id) {
    switch (id) {
      case 'winget':
        return Icons.window_rounded;
      case 'chocolatey':
        return Icons.coffee_rounded;
      case 'scoop':
        return Icons.icecream_rounded;
      case 'npm':
      case 'pnpm':
      case 'yarn':
        return Icons.javascript_rounded;
      case 'pip':
      case 'uv':
      case 'poetry':
        return Icons.code_rounded;
      case 'composer':
      case 'cargo':
      case 'nuget':
        return Icons.inventory_2_rounded;
      default:
        return Icons.terminal_rounded;
    }
  }
}

/// Detail panel for one package manager, including a queryable package list.
class PackageManagerDetail extends ConsumerStatefulWidget {
  const PackageManagerDetail({super.key, required this.manager});

  final PackageManagerAvailabilityView manager;

  @override
  ConsumerState<PackageManagerDetail> createState() => _PackageManagerDetailState();
}

class _PackageManagerDetailState extends ConsumerState<PackageManagerDetail> {
  List<PackageRecord>? _packages;
  bool _loading = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final manager = widget.manager;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 20, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(manager.name, style: theme.textTheme.headlineSmall?.copyWith(fontSize: 21)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              children: <Widget>[
                _row('Executable', manager.executablePath ?? 'not resolved', mono: true),
                _row('Version', manager.version ?? 'unknown', mono: true),
                _row('Supported operations', manager.operations.join(', ')),
                _row('Elevation', manager.requiresElevation ? 'may be required' : 'not required'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (!manager.available)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.warningSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.warning.withAlpha(80)),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.info_outline_rounded, size: 16, color: colors.warning),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      manager.reason ??
                          '${manager.name} was not found on PATH. Providers that depend on it '
                              'are disabled until it is installed.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            )
          else ...<Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text('Installed packages', style: theme.textTheme.titleMedium),
                ),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: _loading
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('List packages'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_error != null)
              Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: colors.danger)),
            if (_packages != null)
              if (_packages!.isEmpty)
                Text(
                  'The manager returned no packages, or listing is not supported for it.',
                  style: theme.textTheme.bodySmall,
                )
              else
                Container(
                  constraints: const BoxConstraints(maxHeight: 380),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.border),
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _packages!.length,
                    itemBuilder: (context, index) {
                      final package = _packages![index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                package.id ?? package.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.mono(size: 11.5),
                              ),
                            ),
                            Text(
                              package.version ?? '',
                              style: theme.textTheme.mono(size: 11, color: colors.textMuted),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
          ],
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool mono = false}) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 150,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: mono
                  ? theme.textTheme.mono(size: 11.5, color: colors.textSecondary)
                  : theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final container = ref.read(containerProvider);
      final adapter = container.registry.byId(widget.manager.id);
      if (adapter == null) {
        setState(() {
          _loading = false;
          _error = 'No adapter is registered for ${widget.manager.id}.';
        });
        return;
      }
      final records = await adapter.listInstalled();
      setState(() {
        _packages = records;
        _loading = false;
      });
    } on Object catch (error) {
      setState(() {
        _loading = false;
        _error = 'Listing failed: $error';
      });
    }
  }
}
