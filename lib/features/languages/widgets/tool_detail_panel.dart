/// The right-hand inspector for a tool.
///
/// Shows only real facts: manifest metadata, detected installations with their
/// on-disk paths, capability badges that reflect implemented behaviour, and
/// verified operation results. Buttons are wired to working services.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/features/languages/widgets/install_dialog.dart';
import 'package:devpilot/features/languages/widgets/verify_dialog.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// Detail panel for a single tool.
class ToolDetailPanel extends ConsumerStatefulWidget {
  const ToolDetailPanel({
    super.key,
    required this.manifest,
    required this.overview,
    required this.onChanged,
    this.onOpenVersionManager,
  });

  final ToolManifest manifest;
  final ToolOverview overview;
  final VoidCallback onChanged;
  final VoidCallback? onOpenVersionManager;

  @override
  ConsumerState<ToolDetailPanel> createState() => _ToolDetailPanelState();
}

class _ToolDetailPanelState extends ConsumerState<ToolDetailPanel> {
  bool _rescanning = false;

  Future<void> _rescan() async {
    setState(() => _rescanning = true);
    try {
      await ref.read(catalogueProvider.notifier).rescanTool(widget.manifest.id);
      widget.onChanged();
    } finally {
      if (mounted) setState(() => _rescanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final manifest = widget.manifest;
    final overview = widget.overview;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[colors.brandMuted, colors.surfaceOverlay],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.borderStrong),
                ),
                child: Icon(manifest.category.icon, size: 22, color: colors.brand),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            manifest.name,
                            style: theme.textTheme.headlineSmall?.copyWith(fontSize: 21),
                          ),
                        ),
                        const SizedBox(width: 10),
                        StatusBadge(
                          label: manifest.category.label,
                          tone: BadgeTone.brand,
                          dense: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(manifest.description, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              FilledButton.icon(
                onPressed: _canInstall(manifest) ? _openInstall : null,
                icon: const Icon(Icons.download_rounded, size: 17),
                label: Text(_canInstall(manifest) ? 'Install version' : 'Install (provider needed)'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _rescanning ? null : _rescan,
                icon: _rescanning
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.radar_rounded, size: 16),
                label: const Text('Re-scan'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: overview.installations.isEmpty ? null : _openVerify,
                icon: const Icon(Icons.verified_outlined, size: 16),
                label: const Text('Verify'),
              ),
              const Spacer(),
              if (manifest.supportsVersionSwitch && widget.onOpenVersionManager != null)
                TextButton.icon(
                  onPressed: widget.onOpenVersionManager,
                  icon: const Icon(Icons.swap_vert_rounded, size: 16),
                  label: const Text('Version manager'),
                ),
            ],
          ),
          if (!_canInstall(manifest)) ...<Widget>[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surfaceOverlay,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.info_outline_rounded, size: 14, color: colors.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      manifest.notes?.isNotEmpty == true
                          ? manifest.notes!
                          : 'DevPilot has no safe installer for this tool yet. '
                              'Detection, verification and documentation are available.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 5,
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const SectionHeader(title: 'Detected installations'),
                      if (overview.installations.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            'Not detected on this machine. '
                            '${manifest.executables.isEmpty ? '' : 'Looked for ${manifest.executables.join(', ')}.'}',
                            style: theme.textTheme.bodySmall,
                          ),
                        )
                      else
                        for (final installation in overview.installations)
                          _InstallationRow(
                            installation: installation,
                            toolName: manifest.name,
                            onChanged: widget.onChanged,
                            onActivated: () {
                              widget.onChanged();
                              ref.read(catalogueProvider.notifier).refresh();
                            },
                          ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 4,
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const SectionHeader(title: 'Capabilities'),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final capability in manifest.sortedCapabilities)
                            _CapabilityPill(capability: capability),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (manifest.requiresElevation)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.shield_outlined, size: 13, color: colors.warning),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Some providers require an elevated shell.',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (manifest.dependencies.isNotEmpty) ...<Widget>[
                        Text('Dependencies', style: theme.textTheme.labelMedium),
                        const SizedBox(height: 4),
                        for (final dependency in manifest.dependencies)
                          Text(
                            '• ${dependency.toolId}'
                            '${dependency.versionConstraint == null ? '' : ' ${dependency.versionConstraint}'}'
                            '${dependency.optional ? ' (optional)' : ''}',
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SectionHeader(title: 'Providers & sources'),
                if (manifest.providers.isEmpty)
                  Text(
                    'No installation provider is declared for this tool.',
                    style: theme.textTheme.bodySmall,
                  )
                else
                  for (final provider in manifest.providers)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            provider.isArchive
                                ? Icons.inventory_2_outlined
                                : Icons.terminal_rounded,
                            size: 14,
                            color: colors.textMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(provider.label, style: theme.textTheme.bodyMedium),
                          ),
                          if (provider.requiresElevation)
                            const StatusBadge(
                              label: 'elevation',
                              tone: BadgeTone.warning,
                              dense: true,
                            ),
                          const SizedBox(width: 6),
                          StatusBadge(
                            label: provider.kind,
                            tone: BadgeTone.neutral,
                            dense: true,
                          ),
                        ],
                      ),
                    ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _LinkChip(
                      label: 'Website',
                      icon: Icons.public_rounded,
                      url: manifest.website,
                    ),
                    _LinkChip(
                      label: 'Documentation',
                      icon: Icons.menu_book_outlined,
                      url: manifest.documentation,
                    ),
                    for (final resource in manifest.resources)
                      _LinkChip(
                        label: resource.label,
                        icon: Icons.open_in_new_rounded,
                        url: resource.url,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (manifest.tags.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final tag in manifest.tags)
                  StatusBadge(label: tag, tone: BadgeTone.neutral, showDot: false, dense: true),
              ],
            ),
          ],
        ],
      ),
    );
  }

  bool _canInstall(ToolManifest manifest) =>
      manifest.capabilities.contains('install') && manifest.providers.isNotEmpty;

  Future<void> _openInstall() async {
    final installed = await showDialog<bool>(
      context: context,
      builder: (context) => InstallDialog(manifest: widget.manifest),
    );
    if (installed == true) {
      widget.onChanged();
      ref.read(catalogueProvider.notifier).refresh();
    }
  }

  Future<void> _openVerify() async {
    await showDialog<void>(
      context: context,
      builder: (context) => VerifyDialog(
        manifest: widget.manifest,
        installations: widget.overview.installations,
      ),
    );
  }
}

class _InstallationRow extends ConsumerWidget {
  const _InstallationRow({
    required this.installation,
    required this.toolName,
    required this.onChanged,
    required this.onActivated,
  });

  final ToolInstallation installation;
  final String toolName;
  final VoidCallback onChanged;
  final VoidCallback onActivated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceOverlay,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: installation.isActive ? colors.brand.withAlpha(110) : colors.border,
        ),
      ),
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
                const StatusBadge(label: 'Active', tone: BadgeTone.success, dense: true),
              if (installation.managedByDevPilot)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: StatusBadge(label: 'Managed', tone: BadgeTone.brand, dense: true),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: StatusBadge(
                    label: installation.source.label,
                    tone: BadgeTone.neutral,
                    dense: true,
                  ),
                ),
              const Spacer(),
              if (!installation.isActive && installation.managedByDevPilot)
                SizedBox(
                  height: 26,
                  child: TextButton(
                    onPressed: () => _activate(context, ref),
                    child: const Text('Activate'),
                  ),
                ),
              if (installation.isRemovable)
                PopupMenuButton<String>(
                  tooltip: 'Installation actions',
                  icon: Icon(Icons.more_vert_rounded, size: 16, color: colors.textMuted),
                  onSelected: (value) {
                    if (value == 'uninstall') _confirmUninstall(context, ref);
                  },
                  itemBuilder: (context) => <PopupMenuEntry<String>>[
                    const PopupMenuItem<String>(
                      value: 'uninstall',
                      child: Text('Remove installation…'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 5),
          if (installation.executablePath != null)
            _pathRow(context, 'executable', installation.executablePath!),
          if (installation.installPath != null)
            _pathRow(context, 'location', installation.installPath!),
          if (installation.verifiedAt != null)
            Text(
              'Verified ${installation.verifiedAt!.toLocal()}'.split('.').first,
              style: theme.textTheme.labelSmall,
            ),
        ],
      ),
    );
  }

  Widget _pathRow(BuildContext context, String label, String value) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 68,
            child: Text(label, style: theme.textTheme.labelSmall),
          ),
          Expanded(
            child: SelectableText(
              value,
              maxLines: 1,
              style: theme.textTheme.mono(size: 10.5, color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _activate(BuildContext context, WidgetRef ref) async {
    final container = ref.read(containerProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Switch active version'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'DevPilot will prepend the path of $toolName ${installation.version} to your '
              'user PATH. The current PATH value is backed up first and can be restored.',
            ),
            const SizedBox(height: 10),
            SelectableText(
              installation.executablePath ?? installation.installPath ?? '',
              style: Theme.of(context).textTheme.mono(size: 11),
            ),
          ],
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
    final messenger = ScaffoldMessenger.of(context);
    try {
      final backupId = await container.versionService.activateManaged(
        toolId: installation.toolId,
        version: installation.version,
        executableDirectory: installation.executablePath ?? installation.installPath ?? '',
      );
      if (installation.id != null && installation.installPath != null) {
        container.installationRepository.setActive(
          installation.toolId,
          installation.id!,
          currentPathValue: installation.installPath!,
        );
      }
      onActivated();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            backupId == null
                ? 'Version ${installation.version} is already active on PATH.'
                : 'Activated ${installation.version}. PATH backup #$backupId created.',
          ),
        ),
      );
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Could not switch version: $error')));
    }
  }

  Future<void> _confirmUninstall(BuildContext context, WidgetRef ref) async {
    final container = ref.read(containerProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove $toolName ${installation.version}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'This permanently deletes the DevPilot-managed installation folder and removes '
              'its PATH entry. A backup of PATH is created first.',
            ),
            const SizedBox(height: 10),
            SelectableText(
              installation.installPath ?? '',
              style: Theme.of(context).textTheme.mono(size: 11),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove installation'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await container.installationCoordinator.uninstallManaged(installation);
    messenger.showSnackBar(SnackBar(content: Text(outcome.message)));
    onChanged();
  }
}

class _CapabilityPill extends StatelessWidget {
  const _CapabilityPill({required this.capability});

  final String capability;

  static const Map<String, (String, String)> definitions = <String, (String, String)>{
    'detect': ('Detect', 'Finds installations on PATH, registry and vendor folders'),
    'version_list': ('Versions', 'Lists versions known to a provider'),
    'install': ('Install', 'Installs a version through a provider'),
    'uninstall': ('Uninstall', 'Removes DevPilot-managed installations'),
    'update': ('Update', 'Upgrades to a newer release'),
    'switch_version': ('Switch', 'Changes the active version safely'),
    'verify': ('Verify', 'Re-runs the executable and checks its version'),
    'project_versions': ('Per-project', 'Pins a version for a project folder'),
    'rollback': ('Rollback', 'Restores a previous version'),
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final definition = definitions[capability];
    final label = definition?.$1 ?? capability;
    final help = definition?.$2 ?? '';
    return Tooltip(
      message: help,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: colors.successSurface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colors.success.withAlpha(60)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.check_rounded, size: 11, color: colors.success),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                fontFamily: 'Inter',
                color: colors.success,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.label, required this.icon, required this.url});

  final String label;
  final IconData icon;
  final String url;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (url.isEmpty) return const SizedBox.shrink();
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: colors.surfaceOverlay,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 12, color: colors.textMuted),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'Inter',
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
