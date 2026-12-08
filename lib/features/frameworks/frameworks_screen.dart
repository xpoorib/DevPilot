/// Framework catalogue with requirement inspection and honest installation
/// guidance.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// Framework browser.
class FrameworksScreen extends ConsumerStatefulWidget {
  const FrameworksScreen({super.key});

  @override
  ConsumerState<FrameworksScreen> createState() => _FrameworksScreenState();
}

class _FrameworksScreenState extends ConsumerState<FrameworksScreen> {
  String? _ecosystemFilter;
  String? _selectedId;
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final catalogue = ref.watch(catalogueProvider);
    final container = ref.watch(containerProvider);
    final frameworks = catalogue.snapshot.frameworks;

    final ecosystems = <String>{for (final f in frameworks) f.ecosystem}.toList()..sort();
    final query = _search.text.trim().toLowerCase();
    final filtered = frameworks.where((framework) {
      if (_ecosystemFilter != null && framework.ecosystem != _ecosystemFilter) return false;
      if (query.isEmpty) return true;
      return framework.tool.name.toLowerCase().contains(query) ||
          framework.tool.description.toLowerCase().contains(query) ||
          framework.ecosystem.contains(query);
    }).toList(growable: false);

    if (_selectedId == null || !filtered.any((f) => f.tool.id == _selectedId)) {
      _selectedId = filtered.isEmpty ? null : filtered.first.tool.id;
    }
    final selected = filtered.where((f) => f.tool.id == _selectedId).toList();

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
                    Text(
                      'Frameworks',
                      style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${frameworks.length} frameworks across ${ecosystems.length} ecosystems. '
                      'Each entry documents its requirements and the ecosystem-native commands '
                      'that install it — DevPilot does not pretend a universal framework installer exists.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Filter frameworks',
                        prefixIcon: Icon(Icons.search_rounded, size: 17),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          _EcosystemChip(
                            label: 'All',
                            selected: _ecosystemFilter == null,
                            onTap: () => setState(() => _ecosystemFilter = null),
                          ),
                          for (final ecosystem in ecosystems)
                            _EcosystemChip(
                              label: _ecosystemName(ecosystem),
                              selected: _ecosystemFilter == ecosystem,
                              onTap: () => setState(() => _ecosystemFilter = ecosystem),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? const EmptyState(
                        icon: Icons.web_asset_off_rounded,
                        title: 'No frameworks found',
                        message: 'Change the ecosystem filter or clear the search field.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(24, 4, 16, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (context, index) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final framework = filtered[index];
                          final runtimeSatisfied = framework.requires
                              .where((r) => !r.optional)
                              .every(
                                (r) => container.installationRepository
                                    .byTool(r.toolId)
                                    .isNotEmpty,
                              );
                          return SurfaceCard(
                            hoverable: true,
                            selected: framework.tool.id == _selectedId,
                            onTap: () => setState(() => _selectedId = framework.tool.id),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: colors.surfaceOverlay,
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(color: colors.border),
                                  ),
                                  child: Icon(
                                    Icons.web_asset_rounded,
                                    size: 17,
                                    color: colors.brand,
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
                                              framework.tool.name,
                                              style: theme.textTheme.titleMedium
                                                  ?.copyWith(fontSize: 14),
                                            ),
                                          ),
                                          StatusBadge(
                                            label: runtimeSatisfied ? 'ready' : 'needs setup',
                                            tone: runtimeSatisfied
                                                ? BadgeTone.success
                                                : BadgeTone.warning,
                                            dense: true,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        framework.tool.description,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        framework.ecosystem,
                                        style: theme.textTheme.mono(
                                          size: 10.5,
                                          color: colors.textMuted,
                                        ),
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
          child: selected.isEmpty
              ? const SizedBox.shrink()
              : _FrameworkInspector(framework: selected.first),
        ),
      ],
    );
  }

  static String _ecosystemName(String id) {
    switch (id) {
      case 'node':
        return 'Node.js';
      case 'php':
        return 'PHP';
      case 'python':
        return 'Python';
      case 'dart':
        return 'Dart';
      case 'dotnet':
        return '.NET';
      case 'ruby':
        return 'Ruby';
      case 'rust':
        return 'Rust';
      case 'java':
        return 'JVM';
      case 'elixir':
        return 'Elixir';
      default:
        return id;
    }
  }
}

class _EcosystemChip extends StatelessWidget {
  const _EcosystemChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? colors.brandMuted : colors.surfaceOverlay,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected ? colors.brand.withAlpha(100) : colors.border,
            ),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              fontSize: 11,
              color: selected ? colors.brand : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _FrameworkInspector extends ConsumerWidget {
  const _FrameworkInspector({required this.framework});

  final FrameworkManifest framework;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final container = ref.watch(containerProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            framework.tool.name,
            style: theme.textTheme.headlineSmall?.copyWith(fontSize: 21),
          ),
          const SizedBox(height: 4),
          Text(framework.tool.description, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              StatusBadge(label: framework.ecosystem, tone: BadgeTone.brand, dense: true),
              for (final platform in framework.platforms)
                StatusBadge(label: platform, tone: BadgeTone.neutral, dense: true),
            ],
          ),
          const SizedBox(height: 16),
          SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SectionHeader(title: 'Requirements'),
                if (framework.requires.isEmpty)
                  Text(
                    'No additional runtime requirements are declared.',
                    style: theme.textTheme.bodySmall,
                  )
                else
                  for (final requirement in framework.requires)
                    _RequirementRow(
                      requirement: requirement,
                      installedVersion: container.installationRepository
                          .byTool(requirement.toolId)
                          .map((i) => i.version)
                          .toList(growable: false),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SectionHeader(title: 'How to install'),
                if (framework.installInstructions.isEmpty)
                  Text('No instructions recorded.', style: theme.textTheme.bodySmall)
                else
                  for (var i = 0; i < framework.installInstructions.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Container(
                            width: 18,
                            height: 18,
                            margin: const EdgeInsets.only(top: 1),
                            decoration: BoxDecoration(
                              color: colors.surfaceOverlay,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                '${i + 1}',
                                style: theme.textTheme.labelSmall?.copyWith(fontSize: 9.5),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SelectableText(
                              framework.installInstructions[i],
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                if (framework.scaffoldCommand != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.codeBackground,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colors.border),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.terminal_rounded, size: 14, color: colors.textMuted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SelectableText(
                            framework.scaffoldCommand!.join(' '),
                            style: theme.textTheme.mono(size: 11.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'DevPilot documents the official scaffolding command. Running it is left to '
                    'you or to your IDE so project folders are never created implicitly.',
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(framework.tool.documentation),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.menu_book_outlined, size: 16),
                label: const Text('Documentation'),
              ),
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(framework.tool.website),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.public_rounded, size: 16),
                label: const Text('Website'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({required this.requirement, required this.installedVersion});

  final ToolDependency requirement;
  final List<String> installedVersion;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final satisfied = installedVersion.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            satisfied
                ? Icons.check_circle_rounded
                : requirement.optional
                    ? Icons.remove_circle_outline_rounded
                    : Icons.error_outline_rounded,
            size: 14,
            color: satisfied
                ? colors.success
                : requirement.optional
                    ? colors.textMuted
                    : colors.warning,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      requirement.toolId,
                      style: theme.textTheme.mono(size: 12, color: colors.textPrimary),
                    ),
                    if (requirement.versionConstraint != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          requirement.versionConstraint!,
                          style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                        ),
                      ),
                    if (requirement.optional)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text('optional', style: theme.textTheme.labelSmall),
                      ),
                    const Spacer(),
                    Text(
                      satisfied ? installedVersion.first : 'not installed',
                      style: theme.textTheme.mono(
                        size: 10.5,
                        color: satisfied ? colors.success : colors.danger,
                      ),
                    ),
                  ],
                ),
                if (requirement.reason != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(requirement.reason!, style: theme.textTheme.labelSmall),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
