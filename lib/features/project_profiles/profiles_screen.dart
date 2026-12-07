/// Project profiles: create, edit, duplicate, activate, import and export.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/project_profile.dart';
import 'package:devpilot/core/services/profile_service.dart';
import 'package:devpilot/core/utilities/time_formats.dart';
import 'package:devpilot/features/project_profiles/widgets/profile_editor_dialog.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// Profiles screen.
class ProfilesScreen extends ConsumerWidget {
  const ProfilesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final profiles = ref.watch(profilesProvider);
    final container = ref.watch(containerProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Project profiles',
                      style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _import(context, ref),
                    icon: const Icon(Icons.file_open_outlined, size: 16),
                    label: const Text('Import JSON'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _create(context, ref),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('New profile'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'A profile pins tool versions and environment variables for a project. Activation '
                'records the profile, can write the ecosystem marker file and applies DevPilot-managed '
                'version pins — it does not sandbox processes DevPilot did not start.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Expanded(
          child: profiles.when(
            data: (list) => list.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: _TemplatesGrid(
                      onPick: (template) => _createFromTemplate(context, ref, template),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
                    children: <Widget>[
                      for (final profile in list)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _ProfileCard(
                            profile: profile,
                            validation: container.profileService.validate(profile),
                            onActivate: () => _activate(context, ref, profile),
                            onEdit: () => _edit(context, ref, profile),
                            onDuplicate: () => _duplicate(context, ref, profile),
                            onExport: () => _export(context, ref, profile),
                            onDelete: () => _delete(context, ref, profile),
                          ),
                        ),
                      const SizedBox(height: 8),
                      _TemplatesGrid(
                        onPick: (template) => _createFromTemplate(context, ref, template),
                        compact: true,
                      ),
                    ],
                  ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(child: Text('$error')),
          ),
        ),
      ],
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final result = await showDialog<ProjectProfile>(
      context: context,
      builder: (context) => const ProfileEditorDialog(),
    );
    if (result == null) return;
    await _persist(context, ref, result);
  }

  Future<void> _createFromTemplate(
    BuildContext context,
    WidgetRef ref,
    ProfileTemplate template,
  ) async {
    final container = ref.read(containerProvider);
    final draft = container.profileService.fromTemplate(template);
    final result = await showDialog<ProjectProfile>(
      context: context,
      builder: (context) => ProfileEditorDialog(initial: draft),
    );
    if (result == null) return;
    await _persist(context, ref, result);
  }

  Future<void> _persist(BuildContext context, WidgetRef ref, ProjectProfile profile) async {
    final container = ref.read(containerProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (profile.id == null) {
        container.profileService.create(profile);
      } else {
        container.profileService.update(profile);
      }
      ref.invalidate(profilesProvider);
      messenger.showSnackBar(SnackBar(content: Text('Profile "${profile.name}" saved.')));
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Could not save profile: $error')));
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, ProjectProfile profile) async {
    final result = await showDialog<ProjectProfile>(
      context: context,
      builder: (context) => ProfileEditorDialog(initial: profile),
    );
    if (result == null) return;
    await _persist(context, ref, result);
  }

  Future<void> _duplicate(BuildContext context, WidgetRef ref, ProjectProfile profile) async {
    final container = ref.read(containerProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (profile.id == null) return;
    try {
      final copy = container.profileService.duplicate(profile.id!);
      ref.invalidate(profilesProvider);
      messenger.showSnackBar(SnackBar(content: Text('Created "${copy.name}".')));
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Duplicate failed: $error')));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, ProjectProfile profile) async {
    final container = ref.read(containerProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${profile.name}"?'),
        content: const Text('Only the profile definition is removed. Project files are not touched.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete profile'),
          ),
        ],
      ),
    );
    if (confirmed != true || profile.id == null) return;
    container.profileService.delete(profile.id!);
    ref.invalidate(profilesProvider);
  }

  Future<void> _export(BuildContext context, WidgetRef ref, ProjectProfile profile) async {
    final container = ref.read(containerProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (profile.id == null) return;
    try {
      final target = '${container.rootPath}${Platform.pathSeparator}exports';
      final path = await container.profileService.exportTo(profile.id!, target);
      messenger.showSnackBar(SnackBar(content: Text('Exported to $path')));
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $error')));
    }
  }

  Future<void> _activate(BuildContext context, WidgetRef ref, ProjectProfile profile) async {
    final container = ref.read(containerProvider);
    final validation = container.profileService.validate(profile);
    final messenger = ScaffoldMessenger.of(context);
    final writeMarker = profile.projectPath != null && profile.projectPath!.isNotEmpty;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Activate "${profile.name}"?'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (validation.issues.isEmpty)
                const Text('Every pinned tool is available on this machine.')
              else
                for (final issue in validation.issues)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          issue.severity == ProfileIssueSeverity.error
                              ? Icons.error_outline_rounded
                              : Icons.info_outline_rounded,
                          size: 14,
                          color: issue.severity == ProfileIssueSeverity.error
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.outline,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(issue.message, style: const TextStyle(fontSize: 12))),
                      ],
                    ),
                  ),
              if (writeMarker) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  'A marker file will be written to ${profile.projectPath}'
                  '${Platform.pathSeparator}.devpilot${Platform.pathSeparator}versions.json.',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: validation.missingRequired.isEmpty
                ? () => Navigator.of(context).pop(true)
                : null,
            child: const Text('Activate'),
          ),
        ],
      ),
    );
    if (confirmed != true || profile.id == null) return;
    try {
      final result = await container.profileService.activate(
        profile.id!,
        writeProjectMarker: writeMarker,
      );
      ref.invalidate(profilesProvider);
      messenger.showSnackBar(SnackBar(content: Text(result.message)));
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Activation failed: $error')));
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final container = ref.read(containerProvider);
    final messenger = ScaffoldMessenger.of(context);
    final json = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import profile JSON'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Paste a DevPilot profile document. Imported profiles are validated and '
                'renamed if the name already exists.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                maxLines: 12,
                style: Theme.of(context).textTheme.mono(size: 11),
                decoration: const InputDecoration(
                  hintText: '{ "schema": "devpilot.profile.v1", ... }',
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (json == null || json.trim().isEmpty) return;
    try {
      final imported = await container.profileService.importFromJson(json);
      ref.invalidate(profilesProvider);
      messenger.showSnackBar(SnackBar(content: Text('Imported "${imported.name}".')));
    } on DevPilotException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.validation,
    required this.onActivate,
    required this.onEdit,
    required this.onDuplicate,
    required this.onExport,
    required this.onDelete,
  });

  final ProjectProfile profile;
  final ProfileValidation validation;
  final VoidCallback onActivate;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[colors.brandMuted, colors.surfaceOverlay],
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.borderStrong),
                ),
                child: Icon(Icons.workspaces_rounded, size: 18, color: colors.brand),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(profile.name, style: theme.textTheme.titleMedium),
                        const SizedBox(width: 8),
                        if (profile.isActive)
                          const StatusBadge(label: 'Active', tone: BadgeTone.success, dense: true)
                        else if (validation.missingRequired.isNotEmpty)
                          const StatusBadge(
                            label: 'Missing dependencies',
                            tone: BadgeTone.danger,
                            dense: true,
                          )
                        else if (validation.issues.isNotEmpty)
                          const StatusBadge(
                            label: 'Warnings',
                            tone: BadgeTone.warning,
                            dense: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      profile.description.isEmpty
                          ? 'No description'
                          : profile.description,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (value) {
                  switch (value) {
                    case 'edit':
                      onEdit();
                    case 'duplicate':
                      onDuplicate();
                    case 'export':
                      onExport();
                    case 'delete':
                      onDelete();
                  }
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(value: 'edit', child: Text('Edit…')),
                  const PopupMenuItem<String>(value: 'duplicate', child: Text('Duplicate')),
                  const PopupMenuItem<String>(value: 'export', child: Text('Export JSON')),
                  const PopupMenuItem<String>(value: 'delete', child: Text('Delete…')),
                ],
              ),
              const SizedBox(width: 6),
              FilledButton.tonal(
                onPressed: profile.isActive ? null : onActivate,
                child: Text(profile.isActive ? 'Active' : 'Activate'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final pin in profile.tools)
                _PinChip(
                  pin: pin,
                  resolved: validation.resolved[pin.toolId],
                ),
            ],
          ),
          if (profile.variables.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final variable in profile.variables)
                  StatusBadge(
                    label: '${variable.name}=${variable.value}',
                    tone: BadgeTone.neutral,
                    showDot: false,
                    dense: true,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              if (profile.projectPath != null && profile.projectPath!.isNotEmpty) ...<Widget>[
                Icon(Icons.folder_outlined, size: 13, color: colors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: SelectableText(
                    profile.projectPath!,
                    maxLines: 1,
                    style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                  ),
                ),
              ] else
                Text('No project folder associated', style: theme.textTheme.labelSmall),
              Text(
                'updated ${TimeFormats.relative(profile.updatedAt)}',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PinChip extends StatelessWidget {
  const _PinChip({required this.pin, required this.resolved});

  final ProfileToolPin pin;
  final ToolInstallation? resolved;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final version = resolved?.version;
    final satisfied = resolved != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: satisfied ? colors.successSurface : colors.surfaceOverlay,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: satisfied ? colors.success.withAlpha(60) : colors.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            satisfied ? Icons.check_rounded : Icons.remove_rounded,
            size: 11,
            color: satisfied ? colors.success : colors.textMuted,
          ),
          const SizedBox(width: 4),
          Text(
            '${pin.toolId}${pin.version == null ? '' : ' ${pin.version}'}'
            '${version == null || pin.version != null ? '' : ' ($version)'}',
            style: theme.textTheme.mono(
              size: 10.5,
              color: satisfied ? colors.success : colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _TemplatesGrid extends StatelessWidget {
  const _TemplatesGrid({required this.onPick, this.compact = false});

  final void Function(ProfileTemplate template) onPick;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.only(bottom: compact ? 8 : 12),
          child: Text(
            compact ? 'Start from a template' : 'Create your first profile',
            style: theme.textTheme.titleMedium,
          ),
        ),
        if (!compact)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Templates pre-fill tool pins and environment variables for common stacks. '
              'You can edit everything before saving.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            for (final template in ProfileTemplate.builtIn)
              SizedBox(
                width: 300,
                child: SurfaceCard(
                  hoverable: true,
                  onTap: () => onPick(template),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(Icons.auto_awesome_rounded, size: 15, color: colors.brand),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              template.name,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        template.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        template.tools.map((t) => t.toolId).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.mono(size: 10, color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
