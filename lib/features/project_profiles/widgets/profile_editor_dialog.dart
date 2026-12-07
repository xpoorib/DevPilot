/// Create/edit dialog for project profiles.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';

import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/project_profile.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// Editor for a [ProjectProfile].
class ProfileEditorDialog extends ConsumerStatefulWidget {
  const ProfileEditorDialog({super.key, this.initial});

  final ProjectProfile? initial;

  @override
  ConsumerState<ProfileEditorDialog> createState() => _ProfileEditorDialogState();
}

class _ProfileEditorDialogState extends ConsumerState<ProfileEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _projectPath;
  late List<ProfileToolPin> _tools;
  late List<ProfileVariable> _variables;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _name = TextEditingController(text: initial?.name ?? '');
    _description = TextEditingController(text: initial?.description ?? '');
    _projectPath = TextEditingController(text: initial?.projectPath ?? '');
    _tools = List<ProfileToolPin>.from(initial?.tools ?? const <ProfileToolPin>[]);
    _variables = List<ProfileVariable>.from(initial?.variables ?? const <ProfileVariable>[]);
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _projectPath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final catalogue = ref.watch(catalogueProvider);
    final selectable = catalogue.snapshot.overviews
        .where((o) => o.category.isVersionManageable)
        .toList(growable: false);

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 780),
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
                      widget.initial?.id == null ? 'New profile' : 'Edit profile',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _name,
                              decoration: const InputDecoration(labelText: 'Profile name'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 4,
                            child: TextField(
                              controller: _projectPath,
                              decoration: const InputDecoration(
                                labelText: 'Project folder (optional)',
                                hintText: r'C:\dev\my-project',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _description,
                        maxLines: 2,
                        decoration: const InputDecoration(labelText: 'Description'),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: <Widget>[
                          Text('Tool pins', style: theme.textTheme.titleSmall),
                          const Spacer(),
                          OutlinedButton.icon(
                            onPressed: () => _addToolPin(selectable),
                            icon: const Icon(Icons.add_rounded, size: 15),
                            label: const Text('Add tool'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (_tools.isEmpty)
                        Text(
                          'No tools pinned. A profile can pin tool versions, environment '
                          'variables, or both.',
                          style: theme.textTheme.bodySmall,
                        )
                      else
                        for (var index = 0; index < _tools.length; index++)
                          _ToolPinRow(
                            pin: _tools[index],
                            installations: ref
                                .read(containerProvider)
                                .installationRepository
                                .byTool(_tools[index].toolId),
                            onRemove: () => setState(() => _tools.removeAt(index)),
                            onVersionChanged: (version) => setState(() {
                              _tools[index] = ProfileToolPin(
                                toolId: _tools[index].toolId,
                                version: version,
                                required: _tools[index].required,
                              );
                            }),
                            onRequiredChanged: (required) => setState(() {
                              _tools[index] = ProfileToolPin(
                                toolId: _tools[index].toolId,
                                version: _tools[index].version,
                                required: required,
                              );
                            }),
                          ),
                      const SizedBox(height: 16),
                      Row(
                        children: <Widget>[
                          Text('Environment variables', style: theme.textTheme.titleSmall),
                          const Spacer(),
                          OutlinedButton.icon(
                            onPressed: () => setState(
                              () => _variables.add(
                                const ProfileVariable(name: '', value: ''),
                              ),
                            ),
                            icon: const Icon(Icons.add_rounded, size: 15),
                            label: const Text('Add variable'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (_variables.isEmpty)
                        Text(
                          'No variables. Variables are stored in the profile and exported with it.',
                          style: theme.textTheme.bodySmall,
                        )
                      else
                        for (var index = 0; index < _variables.length; index++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  flex: 3,
                                  child: TextFormField(
                                    initialValue: _variables[index].name,
                                    onChanged: (value) => _variables[index] =
                                        ProfileVariable(name: value, value: _variables[index].value),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      hintText: 'NAME',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 4,
                                  child: TextFormField(
                                    initialValue: _variables[index].value,
                                    onChanged: (value) => _variables[index] =
                                        ProfileVariable(name: _variables[index].name, value: value),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      hintText: 'value',
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => setState(() => _variables.removeAt(index)),
                                  icon: Icon(
                                    Icons.remove_circle_outline_rounded,
                                    size: 16,
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colors.surfaceOverlay,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: colors.border),
                        ),
                        child: Text(
                          'Profiles describe configuration, not isolation. Activating a profile '
                          'changes DevPilot state and, when enabled, writes a marker file for the '
                          'ecosystem. Processes you start outside DevPilot keep their own environment.',
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  if (widget.initial?.isActive == true)
                    const Text(
                      'This profile is active',
                      style: TextStyle(fontSize: 12),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _save,
                    child: const Text('Save profile'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A profile needs a name.')),
      );
      return;
    }
    final now = DateTime.now();
    final initial = widget.initial;
    final profile = ProjectProfile(
      id: initial?.id,
      name: name,
      description: _description.text.trim(),
      projectPath: _projectPath.text.trim().isEmpty ? null : _projectPath.text.trim(),
      tools: _tools.where((pin) => pin.toolId.isNotEmpty).toList(growable: false),
      variables: _variables
          .where((variable) => variable.name.trim().isNotEmpty)
          .toList(growable: false),
      createdAt: initial?.createdAt ?? now,
      updatedAt: now,
      isActive: initial?.isActive ?? false,
      templateId: initial?.templateId,
    );
    Navigator.of(context).pop(profile);
  }

  Future<void> _addToolPin(List<ToolOverview> selectable) async {
    final chosen = await showDialog<ToolOverview>(
      context: context,
      builder: (context) => _ToolPickerDialog(overviews: selectable),
    );
    if (chosen == null) return;
    if (_tools.any((pin) => pin.toolId == chosen.toolId)) return;
    setState(() {
      _tools.add(ProfileToolPin(toolId: chosen.toolId));
    });
  }
}

class _ToolPinRow extends StatelessWidget {
  const _ToolPinRow({
    required this.pin,
    required this.installations,
    required this.onRemove,
    required this.onVersionChanged,
    required this.onRequiredChanged,
  });

  final ProfileToolPin pin;
  final List<ToolInstallation> installations;
  final VoidCallback onRemove;
  final ValueChanged<String?> onVersionChanged;
  final ValueChanged<bool> onRequiredChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final versions = installations.map((i) => i.version).toSet().toList()..sort();
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceOverlay,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 170,
            child: Text(
              pin.toolId,
              style: theme.textTheme.mono(size: 11.5, color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: versions.isEmpty
                ? Text(
                    'not installed — pin a version later',
                    style: theme.textTheme.labelSmall,
                  )
                : DropdownButtonFormField<String>(
                    value: pin.version,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'any detected version',
                    ),
                    items: <DropdownMenuItem<String>>[
                      const DropdownMenuItem<String>(
                        child: Text('any detected version'),
                      ),
                      for (final version in versions)
                        DropdownMenuItem<String>(value: version, child: Text(version)),
                    ],
                    onChanged: onVersionChanged,
                  ),
          ),
          const SizedBox(width: 10),
          Row(
            children: <Widget>[
              Checkbox(
                value: pin.required,
                onChanged: (value) => onRequiredChanged(value ?? true),
              ),
              Text('required', style: theme.textTheme.labelSmall),
            ],
          ),
          IconButton(
            onPressed: onRemove,
            icon: Icon(Icons.remove_circle_outline_rounded, size: 16, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _ToolPickerDialog extends StatefulWidget {
  const _ToolPickerDialog({required this.overviews});

  final List<ToolOverview> overviews;

  @override
  State<_ToolPickerDialog> createState() => _ToolPickerDialogState();
}

class _ToolPickerDialogState extends State<_ToolPickerDialog> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final filtered = widget.overviews
        .where((o) => query.isEmpty || o.name.toLowerCase().contains(query))
        .toList(growable: false);
    return AlertDialog(
      title: const Text('Add a tool to the profile'),
      content: SizedBox(
        width: 460,
        height: 460,
        child: Column(
          children: <Widget>[
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Search tools',
                prefixIcon: Icon(Icons.search_rounded, size: 17),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final overview = filtered[index];
                  return ListTile(
                    dense: true,
                    leading: Icon(overview.category.icon, size: 16),
                    title: Text(overview.name, style: const TextStyle(fontSize: 13)),
                    subtitle: Text(
                      overview.isDetected
                          ? 'installed ${overview.activeVersion ?? ''}'
                          : 'not installed',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onTap: () => Navigator.of(context).pop(overview),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }
}
