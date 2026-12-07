/// Download & installation centre: live queue with cancel, retry and removal.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:devpilot/app/navigation.dart';
import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/utilities/time_formats.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// The download centre.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  bool _showFinished = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final jobs = ref.watch(downloadJobsProvider);

    return Column(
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
                      'Download & install centre',
                      style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                    ),
                  ),
                  if (jobs.maybeWhen(
                    data: (list) => list.any((j) => j.status.isTerminal),
                    orElse: () => false,
                  ))
                    OutlinedButton.icon(
                      onPressed: () => ref.read(downloadQueueServiceProvider).clearFinished(),
                      icon: const Icon(Icons.cleaning_services_outlined, size: 16),
                      label: const Text('Clear finished'),
                    ),
                  const SizedBox(width: 8),
                  FilterChip(
                    selected: _showFinished,
                    label: const Text('Show finished'),
                    onSelected: (value) => setState(() => _showFinished = value),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Installs are queued, downloaded from official URLs, verified against published '
                'checksums and only then unpacked. Jobs that were interrupted are marked failed on '
                'restart rather than resumed blindly.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: jobs.when(
            data: (list) {
              final visible = _showFinished
                  ? list
                  : list.where((job) => !job.status.isTerminal).toList(growable: false);
              if (visible.isEmpty) {
                return EmptyState(
                  icon: Icons.cloud_download_outlined,
                  title: list.isEmpty ? 'No downloads yet' : 'Nothing active',
                  message: list.isEmpty
                      ? 'Start an installation from any tool panel; queued jobs appear here with '
                          'live progress and a full log.'
                      : 'Every job has finished. Toggle "Show finished" to review the history.',
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
                itemCount: visible.length,
                itemBuilder: (context, index) => _JobCard(job: visible[index]),
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(child: Text('$error')),
          ),
        ),
      ],
    );
  }
}

class _JobCard extends ConsumerWidget {
  const _JobCard({required this.job});

  final DownloadJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final queue = ref.read(downloadQueueServiceProvider);
    final tone = _toneFor(job.status);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            job.title,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusBadge(label: job.status.label, tone: tone, dense: true),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      <String>[
                        if (job.toolId != null) job.toolId!,
                        if (job.version != null) 'v${job.version}',
                        if (job.providerId != null) job.providerId!,
                        if (job.startedAt != null)
                          'started ${TimeFormats.relative(job.startedAt!)}',
                      ].join(' · '),
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (job.status == DownloadStatus.failed ||
                  job.status == DownloadStatus.cancelled)
                TextButton.icon(
                  onPressed: () => queue.retry(job.id),
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('Retry'),
                ),
              if (!job.status.isTerminal)
                TextButton.icon(
                  onPressed: () => queue.cancel(job.id),
                  icon: const Icon(Icons.close_rounded, size: 15),
                  label: const Text('Cancel'),
                ),
              if (job.status.isTerminal)
                TextButton(
                  onPressed: () => queue.remove(job.id),
                  child: const Text('Remove'),
                ),
            ],
          ),
          if (!job.status.isTerminal) ...<Widget>[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: job.status == DownloadStatus.queued
                    ? null
                    : (job.totalBytes == null || job.totalBytes == 0
                        ? null
                        : job.progress),
                minHeight: 6,
                backgroundColor: colors.surfaceOverlay,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Text(
                  job.message ??
                      (job.status == DownloadStatus.queued
                          ? 'Waiting for a free slot…'
                          : '${(job.progress * 100).toStringAsFixed(1)}%'),
                  style: theme.textTheme.labelSmall,
                ),
                const Spacer(),
                if (job.totalBytes != null)
                  Text(
                    '${_formatBytes(job.bytesReceived)} / ${_formatBytes(job.totalBytes!)}',
                    style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                  ),
                if (job.eta != null) ...<Widget>[
                  const SizedBox(width: 10),
                  Text(
                    'ETA ${TimeFormats.duration(job.eta!)}',
                    style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                  ),
                ],
              ],
            ),
          ],
          if (job.errorMessage != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.dangerSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.danger.withAlpha(70)),
              ),
              child: Text(job.errorMessage!, style: theme.textTheme.bodySmall),
            ),
          ],
          if (job.status == DownloadStatus.completed) ...<Widget>[
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Icon(Icons.check_circle_outline_rounded, size: 14, color: colors.success),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Verified and installed'
                    '${job.finishedAt == null ? '' : ' ${TimeFormats.relative(job.finishedAt!)}'}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                if (job.toolId != null)
                  TextButton(
                    onPressed: () {
                      final match = ref
                          .read(catalogueProvider)
                          .snapshot
                          .overviews
                          .where((o) => o.toolId == job.toolId)
                          .toList(growable: false);
                      if (match.isEmpty) return;
                      ref.read(pendingToolSelectionProvider.notifier).state = job.toolId;
                      ref.read(selectedSectionProvider.notifier).state =
                          AppSection.forCategory(match.first.category);
                    },
                    child: const Text('Open tool'),
                  ),
              ],
            ),
          ],
          if (job.logPath != null) ...<Widget>[
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                Icon(Icons.description_outlined, size: 13, color: colors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: SelectableText(
                    job.logPath!,
                    maxLines: 1,
                    style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                  ),
                ),
              ],
            ),
          ],
          if (job.sourceUrl != null) ...<Widget>[
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                Icon(Icons.link_rounded, size: 13, color: colors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: InkWell(
                    onTap: () => launchUrl(
                      Uri.parse(job.sourceUrl!),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: Text(
                      job.sourceUrl!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.mono(size: 10.5, color: colors.brand),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  BadgeTone _toneFor(DownloadStatus status) {
    switch (status) {
      case DownloadStatus.queued:
        return BadgeTone.neutral;
      case DownloadStatus.downloading:
      case DownloadStatus.verifying:
      case DownloadStatus.installing:
        return BadgeTone.brand;
      case DownloadStatus.completed:
        return BadgeTone.success;
      case DownloadStatus.failed:
        return BadgeTone.danger;
      case DownloadStatus.cancelled:
        return BadgeTone.warning;
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
