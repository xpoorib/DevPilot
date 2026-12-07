/// Recent operations and activity feed widgets.
library;

import 'package:flutter/material.dart';

import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// A vertical list of recent installation history entries.
class RecentOperationsList extends StatelessWidget {
  const RecentOperationsList({
    super.key,
    required this.entries,
    this.maxItems = 6,
    this.onOpenLogs,
  });

  final List<InstallationHistoryEntry> entries;
  final int maxItems;
  final VoidCallback? onOpenLogs;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Text(
          'No operations yet. Run a detection scan or install a tool to see history here.',
          style: theme.textTheme.bodySmall,
        ),
      );
    }
    return Column(
      children: <Widget>[
        for (final entry in entries.take(maxItems))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: colors.surfaceOverlay,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: colors.border),
                  ),
                  child: Icon(_iconFor(entry.kind), size: 14, color: colors.textSecondary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              entry.summary ?? entry.kind.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.textPrimary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${entry.toolName ?? entry.toolId} · ${_relative(entry.startedAt)}',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StatusBadge(
                  label: entry.status.label,
                  tone: StatusBadge.toneForStatus(entry.status.id),
                  dense: true,
                ),
              ],
            ),
          ),
        if (onOpenLogs != null && entries.length > maxItems)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onOpenLogs,
              child: Text('View all ${entries.length} operations'),
            ),
          ),
      ],
    );
  }

  static IconData _iconFor(OperationKind kind) {
    switch (kind) {
      case OperationKind.install:
        return Icons.download_rounded;
      case OperationKind.uninstall:
        return Icons.delete_outline_rounded;
      case OperationKind.update:
        return Icons.upgrade_rounded;
      case OperationKind.switchVersion:
        return Icons.swap_horiz_rounded;
      case OperationKind.verify:
        return Icons.verified_outlined;
      case OperationKind.detect:
        return Icons.radar_rounded;
      case OperationKind.profileActivate:
        return Icons.workspaces_rounded;
      case OperationKind.envChange:
        return Icons.tune_rounded;
      case OperationKind.download:
        return Icons.cloud_download_rounded;
      case OperationKind.rollback:
        return Icons.history_rounded;
    }
  }

  static String _relative(DateTime time) {
    final delta = DateTime.now().difference(time);
    if (delta.inMinutes < 1) return 'just now';
    if (delta.inMinutes < 60) return '${delta.inMinutes} min ago';
    if (delta.inHours < 24) return '${delta.inHours} h ago';
    return '${delta.inDays} d ago';
  }
}

/// A compact activity log stream preview.
class ActivityLogPreview extends StatelessWidget {
  const ActivityLogPreview({super.key, required this.entries, this.maxItems = 8});

  final List<ActivityLogEntry> entries;
  final int maxItems;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    if (entries.isEmpty) {
      return Text('No log entries recorded yet.', style: theme.textTheme.bodySmall);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final entry in entries.take(maxItems))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: _levelColor(entry.level, colors),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        entry.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 12.5,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '${entry.category.label} · ${_clock(entry.occurredAt)}',
                        style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Color _levelColor(LogLevel level, AppColors colors) {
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

  String _clock(DateTime time) {
    final local = time.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}:'
        '${local.second.toString().padLeft(2, '0')}';
  }
}
