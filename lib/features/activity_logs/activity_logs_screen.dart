/// Activity logs: every operation DevPilot performed, queryable locally.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/utilities/time_formats.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// Activity log viewer.
class ActivityLogsScreen extends ConsumerStatefulWidget {
  const ActivityLogsScreen({super.key});

  @override
  ConsumerState<ActivityLogsScreen> createState() => _ActivityLogsScreenState();
}

class _ActivityLogsScreenState extends ConsumerState<ActivityLogsScreen> {
  final TextEditingController _search = TextEditingController();
  ActivityLogEntry? _selected;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final logs = ref.watch(activityProvider);
    final level = ref.watch(activityLevelFilter);
    final category = ref.watch(activityCategoryFilter);
    final container = ref.watch(containerProvider);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Activity logs',
                            style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _revealFolder(context, '${container.rootPath}${Platform.pathSeparator}logs'),
                          icon: const Icon(Icons.folder_open_outlined, size: 16),
                          label: const Text('Log folder'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () {
                            ref.invalidate(activityProvider);
                            ref.invalidate(historyProvider);
                          },
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Refresh'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: _search,
                            onChanged: (value) =>
                                ref.read(activitySearch.notifier).state = value,
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'Search messages and tool ids…',
                              prefixIcon: Icon(Icons.search_rounded, size: 17),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        DropdownButton<LogLevel?>(
                          value: level,
                          hint: const Text('All levels'),
                          items: <DropdownMenuItem<LogLevel?>>[
                            const DropdownMenuItem<LogLevel?>(
                              child: Text('All levels'),
                            ),
                            for (final value in LogLevel.values)
                              DropdownMenuItem<LogLevel?>(
                                value: value,
                                child: Text(value.label),
                              ),
                          ],
                          onChanged: (value) =>
                              ref.read(activityLevelFilter.notifier).state = value,
                        ),
                        const SizedBox(width: 10),
                        DropdownButton<LogCategory?>(
                          value: category,
                          hint: const Text('All categories'),
                          items: <DropdownMenuItem<LogCategory?>>[
                            const DropdownMenuItem<LogCategory?>(
                              child: Text('All categories'),
                            ),
                            for (final value in LogCategory.values)
                              DropdownMenuItem<LogCategory?>(
                                value: value,
                                child: Text(value.label),
                              ),
                          ],
                          onChanged: (value) =>
                              ref.read(activityCategoryFilter.notifier).state = value,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Entries come from the local SQLite log table. Process output that can contain '
                      'secrets is written to the per-operation log files instead, not here.',
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: logs.when(
                  data: (entries) {
                    if (entries.isEmpty) {
                      return const EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'No log entries',
                        message:
                            'Run a detection scan or install a tool; every operation is recorded.',
                      );
                    }
                    final selected = _selected ?? entries.first;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(24, 8, 12, 24),
                            itemCount: entries.length,
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              return _LogRow(
                                entry: entry,
                                selected: entry.id == selected.id,
                                onTap: () => setState(() => _selected = entry),
                              );
                            },
                          ),
                        ),
                        Container(width: 1, color: colors.border),
                        SizedBox(
                          width: 390,
                          child: _LogDetails(
                            entry: selected,
                            logDirectory:
                                '${container.rootPath}${Platform.pathSeparator}logs',
                          ),
                        ),
                      ],
                    );
                  },
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (error, _) => Center(child: Text('$error')),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _revealFolder(BuildContext context, String path) async {
    final messenger = ScaffoldMessenger.of(context);
    final directory = Directory(path);
    if (!directory.existsSync()) {
      messenger.showSnackBar(SnackBar(content: Text('Log folder does not exist yet: $path')));
      return;
    }
    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', <String>[path]);
      } else if (Platform.isMacOS) {
        await Process.run('open', <String>[path]);
      } else {
        await Process.run('xdg-open', <String>[path]);
      }
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Could not open the folder: $error')));
    }
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry, required this.selected, required this.onTap});

  final ActivityLogEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colors.sidebarSelected : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? colors.brand.withAlpha(80) : Colors.transparent,
          ),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: _levelColor(entry.level, colors),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 132,
              child: Text(
                TimeFormats.timestamp(entry.occurredAt),
                style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
              ),
            ),
            SizedBox(
              width: 92,
              child: Text(
                entry.category.label,
                style: theme.textTheme.labelSmall,
              ),
            ),
            Expanded(
              child: Text(
                entry.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Color _levelColor(LogLevel level, AppColors colors) {
    switch (level) {
      case LogLevel.debug:
        return colors.textMuted;
      case LogLevel.info:
        return colors.info;
      case LogLevel.warning:
        return colors.warning;
      case LogLevel.error:
        return colors.danger;
    }
  }
}

class _LogDetails extends StatelessWidget {
  const _LogDetails({required this.entry, required this.logDirectory});

  final ActivityLogEntry entry;
  final String logDirectory;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 18, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              StatusBadge(
                label: entry.level.label,
                tone: switch (entry.level) {
                  LogLevel.debug => BadgeTone.neutral,
                  LogLevel.info => BadgeTone.info,
                  LogLevel.warning => BadgeTone.warning,
                  LogLevel.error => BadgeTone.danger,
                },
                dense: true,
              ),
              const SizedBox(width: 6),
              StatusBadge(label: entry.category.label, tone: BadgeTone.neutral, dense: true),
            ],
          ),
          const SizedBox(height: 10),
          Text(entry.message, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          _kv('Timestamp', TimeFormats.timestamp(entry.occurredAt)),
          if (entry.relatedToolId != null) _kv('Tool', entry.relatedToolId!),
          if (entry.operationId != null) _kv('Operation', entry.operationId!),
          if (entry.details != null) ...<Widget>[
            const SizedBox(height: 10),
            Text('Details', style: theme.textTheme.labelSmall),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.codeBackground,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.border),
              ),
              child: SelectableText(
                entry.details!,
                style: theme.textTheme.mono(size: 11, color: colors.textSecondary),
              ),
            ),
          ],
          if (entry.operationId != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              'Full process output for this operation is stored under '
              '$logDirectory${Platform.pathSeparator}operations.',
              style: theme.textTheme.labelSmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _kv(String key, String value) {
    return Builder(
      builder: (context) {
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 92,
                child: Text(key, style: theme.textTheme.labelSmall),
              ),
              Expanded(
                child: SelectableText(
                  value,
                  style: theme.textTheme.mono(size: 11),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
