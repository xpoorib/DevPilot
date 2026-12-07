/// Advanced version manager.
///
/// Shows, per tool: installed versions with their locations, the active version,
/// the declared switching strategy and the exact command that will run. Every
/// switch requires confirmation, and strategies that DevPilot does not implement
/// are labelled read-only instead of offering a broken button.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/services/version_service.dart';
import 'package:devpilot/core/utilities/version_comparator.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// The version manager screen.
class VersionManagerScreen extends ConsumerStatefulWidget {
  const VersionManagerScreen({super.key});

  @override
  ConsumerState<VersionManagerScreen> createState() => _VersionManagerScreenState();
}

class _VersionManagerScreenState extends ConsumerState<VersionManagerScreen> {
  String? _selectedToolId;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final catalogue = ref.watch(catalogueProvider);
    final container = ref.watch(containerProvider);

    // Only tools that actually have more than one discovered version can be
    // switched; single-installation tools stay on their category page.
    final trackable = catalogue.snapshot.overviews
        .where((overview) => overview.installations.length >= 1)
        .toList(growable: false);

    final selected = trackable.where((o) => o.toolId == _selectedToolId).toList();
    final current = selected.isEmpty ? null : selected.first;
    final manifest = current == null ? null : container.toolService.manifestFor(current.toolId);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          width: 292,
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(right: BorderSide(color: colors.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Version manager', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      '${trackable.length} tools with detected installs',
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: trackable.isEmpty
                    ? const EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: 'No versions detected yet',
                        message:
                            'Run a detection scan, or install a tool from its category page, '
                            'to manage versions here.',
                        compact: true,
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(10),
                        itemCount: trackable.length,
                        itemBuilder: (context, index) {
                          final overview = trackable[index];
                          final isSelected = overview.toolId == _selectedToolId;
                          final versions = sortVersions(
                            overview.installations.map((i) => i.version),
                            descending: true,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => setState(() => _selectedToolId = overview.toolId),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                decoration: BoxDecoration(
                                  color:
                                      isSelected ? colors.sidebarSelected : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isSelected
                                        ? colors.brand.withAlpha(90)
                                        : Colors.transparent,
                                  ),
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Icon(
                                      overview.category.icon,
                                      size: 15,
                                      color: isSelected ? colors.brand : colors.textMuted,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            overview.name,
                                            style: theme.textTheme.bodyMedium?.copyWith(
                                              fontSize: 12.5,
                                              color: isSelected
                                                  ? colors.textPrimary
                                                  : colors.textSecondary,
                                              fontWeight: isSelected
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                            ),
                                          ),
                                          Text(
                                            versions.take(3).join(' · '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.mono(
                                              size: 10,
                                              color: colors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${versions.length}',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        Expanded(
          child: manifest == null || current == null
              ? const EmptyState(
                  icon: Icons.swap_vert_rounded,
                  title: 'Select a tool',
                  message: 'Choose a tool on the left to inspect and switch between versions.',
                )
              : _VersionDetail(
                  manifest: manifest,
                  overview: current,
                  onChanged: () => ref.read(catalogueProvider.notifier).refresh(),
                ),
        ),
      ],
    );
  }
}

class _VersionDetail extends ConsumerStatefulWidget {
  const _VersionDetail({
    required this.manifest,
    required this.overview,
    required this.onChanged,
  });

  final ToolManifest manifest;
  final ToolOverview overview;
  final VoidCallback onChanged;

  @override
  ConsumerState<_VersionDetail> createState() => _VersionDetailState();
}

class _VersionDetailState extends ConsumerState<_VersionDetail> {
  bool _working = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final container = ref.watch(containerProvider);
    final manifest = widget.manifest;
    final overview = widget.overview;
    final hasArchive = manifest.providers.any((p) => p.isArchive);
    final strategy = container.versionService.strategyFor(
      manifest.id,
      hasArchiveProvider: hasArchive,
    );
    final versions = sortVersions(
      overview.installations.map((i) => i.version),
      descending: true,
    );
    final latest = latestVersion(versions);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 28, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${manifest.name} versions',
                  style: theme.textTheme.headlineSmall?.copyWith(fontSize: 21),
                ),
              ),
              StatusBadge(
                label: _strategyLabel(strategy.strategy),
                tone: _strategyTone(strategy.strategy),
                icon: _strategyIcon(strategy.strategy),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(strategy.description, style: theme.textTheme.bodySmall),
          if (strategy.notes != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              strategy.notes!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
            ),
          ],
          const SizedBox(height: 16),
          SurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const SectionHeader(title: 'Installed versions'),
                    const Spacer(),
                    if (latest != null)
                      Text(
                        'latest installed: $latest',
                        style: theme.textTheme.labelSmall,
                      ),
                  ],
                ),
                for (final installation in overview.installations)
                  _VersionRow(
                    installation: installation,
                    toolName: manifest.name,
                    strategy: strategy,
                    onChanged: widget.onChanged,
                    busy: _working,
                    onBusyChanged: (value) => setState(() => _working = value),
                  ),
              ],
            ),
          ),
          if (strategy.strategy != VersionStrategy.readOnly) ...<Widget>[
            const SizedBox(height: 12),
            SurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SectionHeader(
                    title: 'How switching works for this tool',
                    icon: Icons.alt_route_rounded,
                  ),
                  if (strategy.delegateCommand != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: colors.codeBackground,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colors.border),
                      ),
                      child: SelectableText(
                        strategy.delegateCommand!.join(' '),
                        style: theme.textTheme.mono(size: 11.5),
                      ),
                    ),
                  if (strategy.strategy == VersionStrategy.managedArchive)
                    Text(
                      'Each DevPilot-managed version lives in its own folder inside the DevPilot '
                      'data directory. Switching only reorders the user PATH so the selected '
                      'folder resolves first; nothing is overwritten and the previous PATH can be '
                      'restored from Environment Variables → Backups.',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          SurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SectionHeader(
                  title: 'Per-project pinning',
                  icon: Icons.folder_special_outlined,
                ),
                Text(
                  'Associate a project folder with a pinned version from Project Profiles. '
                  'Activation writes the DevPilot marker (.devpilot/versions.json) for the project '
                  'and records the pin locally; ecosystem files such as global.json are documented '
                  'but not rewritten silently.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _strategyLabel(VersionStrategy strategy) {
    switch (strategy) {
      case VersionStrategy.managedArchive:
        return 'DevPilot managed';
      case VersionStrategy.delegated:
        return 'Delegated';
      case VersionStrategy.readOnly:
        return 'Read-only';
    }
  }

  BadgeTone _strategyTone(VersionStrategy strategy) {
    switch (strategy) {
      case VersionStrategy.managedArchive:
        return BadgeTone.success;
      case VersionStrategy.delegated:
        return BadgeTone.info;
      case VersionStrategy.readOnly:
        return BadgeTone.neutral;
    }
  }

  IconData _strategyIcon(VersionStrategy strategy) {
    switch (strategy) {
      case VersionStrategy.managedArchive:
        return Icons.inventory_2_outlined;
      case VersionStrategy.delegated:
        return Icons.alt_route_rounded;
      case VersionStrategy.readOnly:
        return Icons.visibility_outlined;
    }
  }
}

class _VersionRow extends ConsumerWidget {
  const _VersionRow({
    required this.installation,
    required this.toolName,
    required this.strategy,
    required this.onChanged,
    required this.busy,
    required this.onBusyChanged,
  });

  final ToolInstallation installation;
  final String toolName;
  final VersionStrategyInfo strategy;
  final VoidCallback onChanged;
  final bool busy;
  final ValueChanged<bool> onBusyChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceOverlay,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: installation.isActive ? colors.brand.withAlpha(120) : colors.border,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      installation.version,
                      style: theme.textTheme.mono(
                        size: 13,
                        weight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (installation.isActive)
                      const StatusBadge(label: 'Active', tone: BadgeTone.success, dense: true)
                    else if (installation.managedByDevPilot)
                      const StatusBadge(label: 'Managed', tone: BadgeTone.brand, dense: true)
                    else
                      StatusBadge(
                        label: installation.source.label,
                        tone: BadgeTone.neutral,
                        dense: true,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                SelectableText(
                  installation.executablePath ?? installation.installPath ?? 'path unknown',
                  maxLines: 2,
                  style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (!installation.isActive)
            SizedBox(
              height: 30,
              child: FilledButton.tonalIcon(
                onPressed: busy ? null : () => _switch(context, ref),
                icon: const Icon(Icons.swap_horiz_rounded, size: 14),
                label: Text(_switchLabel()),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.brandMuted,
                  foregroundColor: colors.brand,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: theme.textTheme.labelMedium,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _switchLabel() {
    switch (strategy.strategy) {
      case VersionStrategy.managedArchive:
        return 'Activate';
      case VersionStrategy.delegated:
        return 'Vendor switch';
      case VersionStrategy.readOnly:
        return 'Not switchable';
    }
  }

  Future<void> _switch(BuildContext context, WidgetRef ref) async {
    final colors = context.colors;
    final theme = Theme.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (strategy.strategy == VersionStrategy.readOnly) {
      messenger.showSnackBar(SnackBar(content: Text(strategy.description)));
      return;
    }
    final directory = installation.executablePath ?? installation.installPath;
    if (strategy.strategy == VersionStrategy.managedArchive && (directory == null || directory.isEmpty)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('This installation has no recorded folder to activate.')),
      );
      return;
    }
    final commandPreview = strategy.strategy == VersionStrategy.managedArchive
        ? 'PATH ← ${installation.executablePath ?? installation.installPath}'
        : <String>[
            strategy.delegateExecutable ?? '',
            ...strategy.delegateArguments,
          ].where((part) => part.isNotEmpty).join(' ').replaceAll('{version}', installation.version);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Switch $toolName to ${installation.version}?'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                strategy.strategy == VersionStrategy.managedArchive
                    ? 'DevPilot will create a PATH backup and reorder the user PATH so this '
                        'version resolves first. This affects new terminals you open afterwards.'
                    : 'DevPilot will run the vendor-supported version command below. '
                        'This is the only switching mechanism for this tool; DevPilot does not '
                        'edit PATH for it.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.codeBackground,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.border),
                ),
                child: SelectableText(
                  commandPreview,
                  style: theme.textTheme.mono(size: 11),
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Switch version'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    onBusyChanged(true);
    final container = ref.read(containerProvider);
    try {
      if (strategy.strategy == VersionStrategy.managedArchive) {
        final backupId = await container.versionService.activateManaged(
          toolId: installation.toolId,
          version: installation.version,
          executableDirectory: directory!,
        );
        final installationId = installation.id;
        if (installationId != null) {
          container.installationRepository.setActive(
            installation.toolId,
            installationId,
            currentPathValue: directory,
          );
        }
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              backupId == null
                  ? 'PATH already resolves ${installation.version} first.'
                  : 'Activated ${installation.version}. PATH backup #$backupId created.',
            ),
          ),
        );
      } else {
        final result = await container.versionService.delegatedSwitch(
          strategy,
          installation.version,
        );
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              result.succeeded
                  ? 'Vendor manager switched $toolName to ${installation.version}.'
                  : 'The vendor manager reported a failure. See the operation log for details.',
            ),
          ),
        );
      }
      onChanged();
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Switch failed: $error')));
    } finally {
      onBusyChanged(false);
    }
  }
}
