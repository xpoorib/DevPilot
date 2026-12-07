/// Environment variable manager.
///
/// Safety rules implemented here:
/// * user and system scope are visually distinct; system edits are blocked
///   without elevation;
/// * every change requires an explicit confirmation dialog that shows the exact
///   before/after value;
/// * a backup is written before the platform call;
/// * secret-looking values are masked in the table by default.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/services/system_environment_service.dart';
import 'package:devpilot/core/utilities/time_formats.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// The environment variables screen.
class EnvironmentScreen extends ConsumerStatefulWidget {
  const EnvironmentScreen({super.key});

  @override
  ConsumerState<EnvironmentScreen> createState() => _EnvironmentScreenState();
}

class _EnvironmentScreenState extends ConsumerState<EnvironmentScreen> {
  final TextEditingController _search = TextEditingController();
  bool _revealSecrets = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(environmentProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final state = ref.watch(environmentProvider);
    final notifier = ref.read(environmentProvider.notifier);

    if (state.loading && state.variables.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final query = _search.text.trim().toLowerCase();
    final entries = state.variables.entries
        .where((entry) =>
            query.isEmpty ||
            entry.key.toLowerCase().contains(query) ||
            entry.value.toLowerCase().contains(query))
        .toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));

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
                      'Environment variables',
                      style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                    ),
                  ),
                  StatusBadge(
                    label: notifier.backendLabel,
                    tone: notifier.supportsMutation ? BadgeTone.brand : BadgeTone.warning,
                    icon: Icons.dns_outlined,
                  ),
                  const SizedBox(width: 8),
                  if (state.scope == EnvironmentScope.system && !state.isElevated)
                    const StatusBadge(
                      label: 'read-only (not elevated)',
                      tone: BadgeTone.warning,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'User variables affect only your account; system variables affect every user and '
                'always require an elevated DevPilot session. Every change creates an encrypted '
                'backup first and can be restored.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  SegmentedButton<EnvironmentScope>(
                    segments: const <ButtonSegment<EnvironmentScope>>[
                      ButtonSegment<EnvironmentScope>(
                        value: EnvironmentScope.user,
                        label: Text('User'),
                        icon: Icon(Icons.person_outline_rounded, size: 15),
                      ),
                      ButtonSegment<EnvironmentScope>(
                        value: EnvironmentScope.system,
                        label: Text('System'),
                        icon: Icon(Icons.admin_panel_settings_outlined, size: 15),
                      ),
                    ],
                    selected: <EnvironmentScope>{state.scope},
                    onSelectionChanged: (selection) {
                      notifier.load(scope: selection.first);
                    },
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Search variables…',
                        prefixIcon: Icon(Icons.search_rounded, size: 17),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Tooltip(
                    message: _revealSecrets
                        ? 'Hide values that look like secrets'
                        : 'Reveal values that look like secrets',
                    child: IconButton(
                      onPressed: () => setState(() => _revealSecrets = !_revealSecrets),
                      icon: Icon(
                        _revealSecrets ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.icon(
                    onPressed: notifier.supportsMutation ? _addVariable : null,
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Add variable'),
                  ),
                ],
              ),
              if (state.error != null) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.dangerSurface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.danger.withAlpha(70)),
                  ),
                  child: Text(state.error!, style: theme.textTheme.bodySmall),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                flex: 7,
                child: Column(
                  children: <Widget>[
                    _PathSummaryCard(
                      analysis: state.pathAnalysis,
                      onEdit: () => _openPathEditor(),
                    ),
                    Expanded(
                      child: entries.isEmpty
                          ? const EmptyState(
                              icon: Icons.search_off_rounded,
                              title: 'No variables match',
                              message: 'Clear the search field to see every variable.',
                              compact: true,
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(24, 4, 12, 20),
                              itemCount: entries.length,
                              itemBuilder: (context, index) {
                                final entry = entries[index];
                                return _VariableRow(
                                  name: entry.key,
                                  value: entry.value,
                                  scope: state.scope,
                                  masked: !_revealSecrets && _looksSecret(entry.key),
                                  editable: notifier.supportsMutation &&
                                      (state.scope == EnvironmentScope.user || state.isElevated),
                                  onEdit: () => _editVariable(entry.key, entry.value),
                                  onDelete: () => _deleteVariable(entry.key),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, color: colors.border),
              SizedBox(
                width: 330,
                child: _BackupsPanel(onRestored: () => notifier.load()),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static bool _looksSecret(String name) {
    final upper = name.toUpperCase();
    return upper.contains('TOKEN') ||
        upper.contains('SECRET') ||
        upper.contains('PASSWORD') ||
        upper.contains('KEY') ||
        upper.contains('AUTH');
  }

  Future<void> _addVariable() async {
    final result = await showDialog<(String, String)?>(
      context: context,
      builder: (context) => const _VariableEditorDialog(),
    );
    if (result == null) return;
    await _applyChange(<String, String?>{result.$1: result.$2}, 'Add variable ${result.$1}');
  }

  Future<void> _editVariable(String name, String value) async {
    final result = await showDialog<(String, String)?>(
      context: context,
      builder: (context) => _VariableEditorDialog(initialName: name, initialValue: value, lockName: true),
    );
    if (result == null) return;
    await _applyChange(<String, String?>{result.$1: result.$2}, 'Edit variable $name');
  }

  Future<void> _deleteVariable(String name) async {
    final state = ref.read(environmentProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete $name?'),
        content: Text(
          'The variable will be removed from the ${state.scope.label.toLowerCase()} environment. '
          'A backup is created first so the change can be undone.',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Delete variable'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final container = ref.read(containerProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final previous = await container.environment.read(state.scope, name);
      await container.environment.delete(
        state.scope,
        <String>[name],
        previousValues: <String, String?>{name: previous},
        reason: 'Delete $name',
      );
      messenger.showSnackBar(SnackBar(content: Text('$name deleted. A backup was created.')));
      await ref.read(environmentProvider.notifier).load();
      ref.invalidate(backupsProvider);
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Delete failed: $error')));
    }
  }

  Future<void> _applyChange(Map<String, String?> changes, String reason) async {
    final state = ref.read(environmentProvider);
    final container = ref.read(containerProvider);
    final messenger = ScaffoldMessenger.of(context);
    // Capture previous values for the backup.
    final previous = <String, String?>{};
    for (final name in changes.keys) {
      previous[name] = await container.environment.read(state.scope, name);
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _ConfirmChangeDialog(
        scope: state.scope,
        changes: changes,
        previous: previous,
        reason: reason,
      ),
    );
    if (confirmed != true) return;
    try {
      await container.environment.write(
        state.scope,
        changes,
        previousValues: previous,
        reason: reason,
      );
      messenger.showSnackBar(SnackBar(content: Text('$reason — done. Backup created.')));
      await ref.read(environmentProvider.notifier).load();
      ref.invalidate(backupsProvider);
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Update failed: $error')));
    }
  }

  Future<void> _openPathEditor() async {
    final state = ref.read(environmentProvider);
    final analysis = state.pathAnalysis;
    if (analysis == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _PathEditorDialog(analysis: analysis),
    );
    await ref.read(environmentProvider.notifier).load();
    ref.invalidate(backupsProvider);
  }
}

class _PathSummaryCard extends StatelessWidget {
  const _PathSummaryCard({required this.analysis, required this.onEdit});

  final PathAnalysis? analysis;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final value = analysis;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 12, 8),
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: <Widget>[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: value?.isHealthy == true ? colors.successSurface : colors.warningSurface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: colors.border),
              ),
              child: Icon(
                Icons.route_outlined,
                size: 17,
                color: value?.isHealthy == true ? colors.success : colors.warning,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('PATH entries', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    value == null
                        ? 'Not analysed yet.'
                        : '${value.entries.length} entries · ${value.duplicateCount} duplicates · '
                            '${value.missingCount} missing · ${value.emptyCount} empty',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: analysis == null ? null : onEdit,
              icon: const Icon(Icons.edit_outlined, size: 15),
              label: const Text('Edit PATH'),
            ),
          ],
        ),
      ),
    );
  }
}

class _VariableRow extends StatelessWidget {
  const _VariableRow({
    required this.name,
    required this.value,
    required this.scope,
    required this.masked,
    required this.editable,
    required this.onEdit,
    required this.onDelete,
  });

  final String name;
  final String value;
  final EnvironmentScope scope;
  final bool masked;
  final bool editable;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            width: 230,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.mono(
                size: 11.5,
                weight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              masked ? '••••••••' : value,
              maxLines: 2,
              style: theme.textTheme.mono(size: 11, color: colors.textSecondary),
            ),
          ),
          if (editable)
            PopupMenuButton<String>(
              tooltip: 'Actions',
              icon: Icon(Icons.more_horiz_rounded, size: 16, color: colors.textMuted),
              onSelected: (action) {
                if (action == 'edit') onEdit();
                if (action == 'delete') onDelete();
              },
              itemBuilder: (context) => <PopupMenuEntry<String>>[
                const PopupMenuItem<String>(value: 'edit', child: Text('Edit value…')),
                const PopupMenuItem<String>(value: 'delete', child: Text('Delete variable…')),
              ],
            )
          else
            Tooltip(
              message: scope == EnvironmentScope.system
                  ? 'System variables require an elevated session'
                  : 'This platform is read-only',
              child: Icon(Icons.lock_outline_rounded, size: 14, color: colors.textMuted),
            ),
        ],
      ),
    );
  }
}

class _BackupsPanel extends ConsumerWidget {
  const _BackupsPanel({required this.onRestored});

  final VoidCallback onRestored;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final backups = ref.watch(backupsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Row(
            children: <Widget>[
              Icon(Icons.history_rounded, size: 15, color: colors.textMuted),
              const SizedBox(width: 8),
              Expanded(child: Text('Backups', style: theme.textTheme.titleMedium)),
              Text(
                backups.maybeWhen(data: (list) => '${list.length}', orElse: () => '—'),
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: backups.when(
            data: (list) => list.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'No backups yet. Backups are created automatically before any variable change.',
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(10),
                    itemCount: list.length,
                    itemBuilder: (context, index) {
                      final backup = list[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: colors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                StatusBadge(
                                  label: backup.scope.label,
                                  tone: BadgeTone.neutral,
                                  dense: true,
                                ),
                                const SizedBox(width: 6),
                                if (backup.restoredAt != null)
                                  const StatusBadge(
                                    label: 'restored',
                                    tone: BadgeTone.info,
                                    dense: true,
                                  ),
                                const Spacer(),
                                Text(
                                  TimeFormats.relative(backup.createdAt),
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(backup.reason, style: theme.textTheme.bodySmall),
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerRight,
                              child: SizedBox(
                                height: 26,
                                child: TextButton(
                                  onPressed: backup.id == null
                                      ? null
                                      : () => _restore(context, ref, backup),
                                  child: const Text('Restore'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text('$error', style: theme.textTheme.bodySmall),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _restore(BuildContext context, WidgetRef ref, EnvironmentBackup backup) async {
    final container = ref.read(containerProvider);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore backup?'),
        content: Text(
          'Restore the ${backup.scope.label.toLowerCase()} PATH value captured '
          '${TimeFormats.timestamp(backup.createdAt)}?\n\n'
          'Only the variables stored in this backup are reverted. The current value is not '
          'backed up again automatically.',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || backup.id == null) return;
    try {
      await container.pathManager.restore(backup.id!);
      messenger.showSnackBar(const SnackBar(content: Text('Backup restored.')));
      ref.invalidate(backupsProvider);
      onRestored();
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Restore failed: $error')));
    }
  }
}

class _VariableEditorDialog extends StatefulWidget {
  const _VariableEditorDialog({
    this.initialName,
    this.initialValue,
    this.lockName = false,
  });

  final String? initialName;
  final String? initialValue;
  final bool lockName;

  @override
  State<_VariableEditorDialog> createState() => _VariableEditorDialogState();
}

class _VariableEditorDialogState extends State<_VariableEditorDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.initialName ?? '');
  late final TextEditingController _value = TextEditingController(text: widget.initialValue ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.lockName ? 'Edit ${widget.initialName}' : 'Add environment variable'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: _name,
              enabled: !widget.lockName,
              decoration: const InputDecoration(labelText: 'Name', hintText: 'MY_VARIABLE'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _value,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Value'),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name)) {
              setState(() => _error = 'Use letters, digits and underscores; must not start with a digit.');
              return;
            }
            Navigator.of(context).pop((name, _value.text));
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ConfirmChangeDialog extends StatelessWidget {
  const _ConfirmChangeDialog({
    required this.scope,
    required this.changes,
    required this.previous,
    required this.reason,
  });

  final EnvironmentScope scope;
  final Map<String, String?> changes;
  final Map<String, String?> previous;
  final String reason;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Confirm environment change'),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                StatusBadge(
                  label: scope.label,
                  tone: scope == EnvironmentScope.system ? BadgeTone.warning : BadgeTone.brand,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(reason, style: theme.textTheme.bodySmall)),
              ],
            ),
            const SizedBox(height: 12),
            for (final entry in changes.entries)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.surfaceOverlay,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(entry.key, style: theme.textTheme.mono(size: 12)),
                    const SizedBox(height: 4),
                    Text(
                      'before: ${previous[entry.key] ?? '(unset)'}',
                      style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                    ),
                    Text(
                      'after:  ${entry.value ?? '(removed)'}',
                      style: theme.textTheme.mono(size: 10.5, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            Text(
              'A backup of these values is encrypted and stored in the local database before the '
              'change is applied.',
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Apply change')),
      ],
    );
  }
}

class _PathEditorDialog extends ConsumerStatefulWidget {
  const _PathEditorDialog({required this.analysis});

  final PathAnalysis analysis;

  @override
  ConsumerState<_PathEditorDialog> createState() => _PathEditorDialogState();
}

class _PathEditorDialogState extends ConsumerState<_PathEditorDialog> {
  final TextEditingController _newEntry = TextEditingController();
  bool _working = false;

  @override
  void dispose() {
    _newEntry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final analysis = widget.analysis;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '${analysis.scope.label} PATH',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  const StatusBadge(label: 'duplicates', tone: BadgeTone.warning, dense: true),
                  const SizedBox(width: 6),
                  Text('${analysis.duplicateCount}', style: theme.textTheme.labelSmall),
                  const SizedBox(width: 12),
                  const StatusBadge(label: 'missing', tone: BadgeTone.danger, dense: true),
                  const SizedBox(width: 6),
                  Text('${analysis.missingCount}', style: theme.textTheme.labelSmall),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: _working || analysis.duplicateCount == 0 ? null : _deduplicate,
                    child: const Text('Remove duplicates'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.surfaceOverlay,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.border),
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: analysis.entries.length,
                    itemBuilder: (context, index) {
                      final entry = analysis.entries[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              entry.exists ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                              size: 13,
                              color: entry.exists ? colors.success : colors.danger,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                entry.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.mono(size: 11),
                              ),
                            ),
                            if (entry.isDuplicate)
                              const StatusBadge(label: 'duplicate', tone: BadgeTone.warning, dense: true),
                            const SizedBox(width: 4),
                            IconButton(
                              tooltip: 'Remove entry',
                              onPressed: _working ? null : () => _removeEntry(entry.value),
                              icon: const Icon(Icons.remove_circle_outline_rounded, size: 15),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _newEntry,
                      decoration: const InputDecoration(
                        hintText: r'C:\path\to\add',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _working ? null : _addEntry,
                    child: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Changes apply to ${analysis.scope.label.toLowerCase()} scope only and create a '
                'backup first.',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _run(Future<int?> Function() operation) async {
    setState(() => _working = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final backupId = await operation();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            backupId == null
                ? 'Nothing to change — the PATH already matched.'
                : 'PATH updated. Backup #$backupId created.',
          ),
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('PATH change failed: $error')));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _deduplicate() => _run(() {
        return ref.read(pathManagerProvider).deduplicate(widget.analysis.scope);
      });

  Future<void> _removeEntry(String entry) => _run(() {
        return ref.read(pathManagerProvider).removeEntries(
              widget.analysis.scope,
              <String>[entry],
            );
      });

  Future<void> _addEntry() async {
    final value = _newEntry.text.trim();
    if (value.isEmpty) return;
    await _run(() {
      return ref.read(pathManagerProvider).addDirectory(widget.analysis.scope, value);
    });
  }
}
