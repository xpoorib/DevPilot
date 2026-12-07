/// A reusable master/detail browser for tool categories.
///
/// Languages, SDKs & Runtimes and Developer Tools share the same interaction
/// model: filter by detection state, open a tool, inspect real installations,
/// and launch installs or version changes. The category is a parameter rather
/// than three duplicated screens.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/navigation.dart';
import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/features/languages/widgets/tool_detail_panel.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';

/// Filter applied to the tool list.
enum ToolFilter {
  all('All', Icons.apps_rounded),
  detected('Detected', Icons.check_circle_outline_rounded),
  notDetected('Not detected', Icons.radio_button_unchecked_rounded),
  updates('Updates', Icons.upgrade_rounded);

  const ToolFilter(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The master/detail browser.
class ToolBrowser extends ConsumerStatefulWidget {
  const ToolBrowser({
    super.key,
    required this.categories,
    required this.emptyTitle,
    required this.emptyMessage,
    this.header,
    this.showVersionsOnly = false,
  });

  final Set<ToolCategory> categories;
  final String emptyTitle;
  final String emptyMessage;
  final Widget? header;
  final bool showVersionsOnly;

  @override
  ConsumerState<ToolBrowser> createState() => _ToolBrowserState();
}

class _ToolBrowserState extends ConsumerState<ToolBrowser> {
  ToolFilter _filter = ToolFilter.all;
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final catalogue = ref.watch(catalogueProvider);
    final search = ref.watch(searchQueryProvider);
    final pendingSelection = ref.watch(pendingToolSelectionProvider);
    final container = ref.watch(containerProvider);

    final all = catalogue.snapshot.overviews
        .where((o) => widget.categories.contains(o.category))
        .toList(growable: false);

    final filtered = all.where((overview) {
      // Search.
      final manifest = container.toolService.manifestFor(overview.toolId);
      final normalized = search.trim().toLowerCase();
      if (normalized.isNotEmpty) {
        final matches = overview.name.toLowerCase().contains(normalized) ||
            overview.description.toLowerCase().contains(normalized) ||
            overview.toolId.contains(normalized) ||
            (manifest?.tags.any((tag) => tag.contains(normalized)) ?? false);
        if (!matches) return false;
      }
      switch (_filter) {
        case ToolFilter.detected:
          return overview.isDetected;
        case ToolFilter.notDetected:
          return !overview.isDetected;
        case ToolFilter.updates:
          return overview.updateAvailable;
        case ToolFilter.all:
          if (widget.showVersionsOnly && !overview.isDetected) return false;
          return true;
      }
    }).toList(growable: false);

    // A navigation request from another screen wins for one build, then the
    // pending marker is cleared by the post-frame callback below.
    if (pendingSelection != null) {
      final requested = filtered.where((o) => o.toolId == pendingSelection);
      if (requested.isNotEmpty) {
        _selectedId = requested.first.toolId;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(pendingToolSelectionProvider.notifier).state = null;
      });
    } else if (_selectedId == null || !filtered.any((o) => o.toolId == _selectedId)) {
      // Keep a sensible selection.
      _selectedId = filtered.isEmpty ? null : filtered.first.toolId;
    }

    final selectedOverview = filtered.where((o) => o.toolId == _selectedId).toList();
    final selectedManifest =
        selectedOverview.isEmpty ? null : container.toolService.manifestFor(selectedOverview.first.toolId);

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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (widget.header != null) widget.header!,
                    Row(
                      children: <Widget>[
                        for (final filter in ToolFilter.values)
                          if (filter != ToolFilter.updates ||
                              all.any((o) => o.updateAvailable))
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _FilterChip(
                                label: filter.label,
                                icon: filter.icon,
                                selected: _filter == filter,
                                count: _countFor(filter, all),
                                onTap: () => setState(() => _filter = filter),
                              ),
                            ),
                        const Spacer(),
                        Text(
                          '${filtered.length} of ${all.length}',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? EmptyState(
                        icon: Icons.search_off_rounded,
                        title: widget.emptyTitle,
                        message: widget.emptyMessage,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(24, 4, 16, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (context, index) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final overview = filtered[index];
                          final manifest =
                              container.toolService.manifestFor(overview.toolId);
                          return _ToolListItem(
                            overview: overview,
                            manifest: manifest,
                            selected: overview.toolId == _selectedId,
                            onTap: () => setState(() => _selectedId = overview.toolId),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        Container(
          width: 1,
          color: colors.border,
        ),
        Expanded(
          flex: 6,
          child: selectedManifest == null || selectedOverview.isEmpty
              ? const SizedBox.shrink()
              : ToolDetailPanel(
                  manifest: selectedManifest,
                  overview: selectedOverview.first,
                  onChanged: () => ref.read(catalogueProvider.notifier).refresh(),
                  onOpenVersionManager: () {
                    ref.read(selectedSectionProvider.notifier).state =
                        AppSection.versionManager;
                  },
                ),
        ),
      ],
    );
  }

  int _countFor(ToolFilter filter, List<ToolOverview> all) {
    switch (filter) {
      case ToolFilter.all:
        return all.length;
      case ToolFilter.detected:
        return all.where((o) => o.isDetected).length;
      case ToolFilter.notDetected:
        return all.where((o) => !o.isDetected).length;
      case ToolFilter.updates:
        return all.where((o) => o.updateAvailable).length;
    }
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? colors.brandMuted : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? colors.brand.withAlpha(90) : colors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 13, color: selected ? colors.brand : colors.textMuted),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: selected ? colors.brand : colors.textSecondary,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              '$count',
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected ? colors.brand : colors.textMuted,
                fontSize: 10.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolListItem extends StatelessWidget {
  const _ToolListItem({
    required this.overview,
    required this.manifest,
    required this.selected,
    required this.onTap,
  });

  final ToolOverview overview;
  final ToolManifest? manifest;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return SurfaceCard(
      selected: selected,
      hoverable: true,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: overview.isDetected ? colors.brandMuted : colors.surfaceOverlay,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: colors.border),
            ),
            child: Icon(
              overview.category.icon,
              size: 17,
              color: overview.isDetected ? colors.brand : colors.textMuted,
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
                        overview.name,
                        style: theme.textTheme.titleMedium?.copyWith(fontSize: 14),
                      ),
                    ),
                    if (overview.updateAvailable)
                      const StatusBadge(
                        label: 'Update',
                        tone: BadgeTone.warning,
                        dense: true,
                      )
                    else if (overview.isDetected)
                      StatusBadge(
                        label: overview.activeVersion ?? 'Detected',
                        tone: BadgeTone.success,
                        dense: true,
                      )
                    else
                      const StatusBadge(label: 'Not detected', dense: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  overview.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    if (overview.installations.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Text(
                          '${overview.installations.length} '
                          'version${overview.installations.length == 1 ? '' : 's'}',
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.textSecondary),
                        ),
                      ),
                    for (final capability in (manifest?.sortedCapabilities ?? const <String>[]).take(3))
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: _CapabilityTag(capability: capability),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CapabilityTag extends StatelessWidget {
  const _CapabilityTag({required this.capability});

  final String capability;

  static const Map<String, String> labels = <String, String>{
    'detect': 'Detect',
    'version_list': 'Versions',
    'install': 'Install',
    'uninstall': 'Uninstall',
    'update': 'Update',
    'switch_version': 'Switch',
    'verify': 'Verify',
    'project_versions': 'Per-project',
    'rollback': 'Rollback',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: colors.surfaceOverlay,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        labels[capability] ?? capability,
        style: TextStyle(
          fontSize: 9.5,
          fontFamily: 'Inter',
          fontWeight: FontWeight.w500,
          color: colors.textMuted,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
