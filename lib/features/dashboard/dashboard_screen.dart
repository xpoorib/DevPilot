/// The DevPilot dashboard.
///
/// Every value on this screen is read from the local machine and the database:
/// detection results, installation history, diagnostics findings, download jobs
/// and live environment statistics. Nothing is hardcoded demonstration data.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/navigation.dart';
import 'package:devpilot/app/providers.dart';
import 'package:devpilot/app/shell/app_shell.dart';
import 'package:devpilot/core/models/diagnostics.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/features/dashboard/widgets/activity_feed.dart';
import 'package:devpilot/shared/components/stat_tile.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// The landing screen.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogue = ref.watch(catalogueProvider);
    final snapshot = catalogue.snapshot;
    final history = ref.watch(historyProvider);
    final diagnostics = ref.watch(diagnosticsProvider);
    final systemSummary = ref.watch(systemSummaryProvider);
    final downloads = ref.watch(downloadJobsProvider);
    final colors = context.colors;
    final theme = Theme.of(context);

    final languages = snapshot.byCategory(ToolCategory.language);
    final frameworks = snapshot.byCategory(ToolCategory.framework);
    final sdks = snapshot.byCategory(ToolCategory.sdk);
    final runtimes = snapshot.byCategory(ToolCategory.runtime);
    final developerTools = snapshot.byCategory(ToolCategory.developerTool);
    final packageManagers = snapshot.byCategory(ToolCategory.packageManager);
    final installedLanguages = languages.where((o) => o.isDetected).length;
    final installedFrameworks = frameworks.where((o) => o.isDetected).length;
    final installedSdks = <ToolOverview>[...sdks, ...runtimes].where((o) => o.isDetected).toList();
    final installedTools = developerTools.where((o) => o.isDetected).length;
    final activeJobs = downloads.maybeWhen(
      data: (jobs) => jobs.where((j) => !j.status.isTerminal).length,
      orElse: () => 0,
    );

    return PageScaffold(
      children: <Widget>[
        _HeroBanner(
          isScanning: catalogue.isScanning,
          scanProgress: catalogue.scanProgress,
          scanningTool: catalogue.scanningToolId,
          detected: snapshot.detectedCount,
          total: snapshot.totalTools,
          onScan: () => ref.read(catalogueProvider.notifier).scanAll(),
        ),
        const SizedBox(height: 18),
        if (catalogue.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _ErrorBanner(message: catalogue.error!),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 1180
                ? 6
                : constraints.maxWidth > 860
                    ? 3
                    : 2;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Development tools detected',
                    value: '${snapshot.detectedCount}',
                    icon: Icons.radar_rounded,
                    caption: 'of ${snapshot.totalTools}',
                    onTap: () => ref.read(selectedSectionProvider.notifier).state =
                        AppSection.languages,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Installed languages',
                    value: '$installedLanguages',
                    icon: Icons.code_rounded,
                    accent: colors.info,
                    caption: '${languages.length} catalogued',
                    onTap: () => ref.read(selectedSectionProvider.notifier).state =
                        AppSection.languages,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Detected frameworks',
                    value: '$installedFrameworks',
                    icon: Icons.web_asset_rounded,
                    accent: colors.brandGradientEnd,
                    caption: '${snapshot.frameworks.length} catalogued',
                    onTap: () => ref.read(selectedSectionProvider.notifier).state =
                        AppSection.frameworks,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Available updates',
                    value: '${snapshot.updatesAvailable}',
                    icon: Icons.upgrade_rounded,
                    accent: snapshot.updatesAvailable > 0 ? colors.warning : colors.success,
                    caption: snapshot.updatesAvailable > 0 ? 'action required' : 'up to date',
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'SDKs & runtimes active',
                    value: '${installedSdks.length}',
                    icon: Icons.developer_board_rounded,
                    accent: colors.success,
                    caption: '${sdks.length + runtimes.length} catalogued',
                    onTap: () => ref.read(selectedSectionProvider.notifier).state =
                        AppSection.sdksRuntimes,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatTile(
                    label: 'Developer applications',
                    value: '$installedTools',
                    icon: Icons.build_circle_rounded,
                    accent: colors.warning,
                    caption: '${developerTools.length} catalogued',
                    onTap: () => ref.read(selectedSectionProvider.notifier).state =
                        AppSection.developerTools,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth > 1080;
            final mainColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _HealthCard(
                  diagnostics: diagnostics,
                  onOpen: () => ref.read(selectedSectionProvider.notifier).state =
                      AppSection.diagnostics,
                  onRerun: () => ref.read(diagnosticsProvider.notifier).run(),
                ),
                const SizedBox(height: 14),
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SectionHeader(
                        title: 'Environment inventory',
                        subtitle: 'Detected across every catalogue category',
                        icon: Icons.layers_outlined,
                      ),
                      _CategoryBreakdown(
                        groups: <_CategoryGroup>[
                          _CategoryGroup(
                            label: 'Languages',
                            category: ToolCategory.language,
                            overviews: languages,
                            accent: colors.info,
                          ),
                          _CategoryGroup(
                            label: 'SDKs',
                            category: ToolCategory.sdk,
                            overviews: sdks,
                            accent: colors.success,
                          ),
                          _CategoryGroup(
                            label: 'Runtimes',
                            category: ToolCategory.runtime,
                            overviews: runtimes,
                            accent: colors.brandGradientEnd,
                          ),
                          _CategoryGroup(
                            label: 'Package managers',
                            category: ToolCategory.packageManager,
                            overviews: packageManagers,
                            accent: colors.warning,
                          ),
                          _CategoryGroup(
                            label: 'Developer tools',
                            category: ToolCategory.developerTool,
                            overviews: developerTools,
                            accent: colors.brand,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SectionHeader(
                        title: 'Recent operations',
                        subtitle: 'Installation, configuration and scan history',
                        icon: Icons.history_rounded,
                        trailing: TextButton(
                          onPressed: () => ref
                              .read(selectedSectionProvider.notifier)
                              .state = AppSection.activityLogs,
                          child: const Text('Activity'),
                        ),
                      ),
                      history.when(
                        data: (entries) => RecentOperationsList(entries: entries),
                        loading: () => const Padding(
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child: LinearProgressIndicator(minHeight: 2),
                        ),
                        error: (error, _) => Text(
                          'History is unavailable: $error',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final sideColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _DownloadActivityCard(
                  activeJobs: activeJobs,
                  onOpen: () => ref.read(selectedSectionProvider.notifier).state =
                      AppSection.downloads,
                ),
                const SizedBox(height: 14),
                _SystemSummaryCard(summary: systemSummary),
                const SizedBox(height: 14),
                _QuickActions(
                  onNavigate: (section) =>
                      ref.read(selectedSectionProvider.notifier).state = section,
                ),
                const SizedBox(height: 14),
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SectionHeader(
                        title: 'Live activity',
                        icon: Icons.bolt_rounded,
                      ),
                      _LiveLogTail(),
                    ],
                  ),
                ),
              ],
            );

            if (!wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[mainColumn, const SizedBox(height: 14), sideColumn],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 6, child: mainColumn),
                const SizedBox(width: 14),
                Expanded(flex: 4, child: sideColumn),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.isScanning,
    required this.scanProgress,
    required this.scanningTool,
    required this.detected,
    required this.total,
    required this.onScan,
  });

  final bool isScanning;
  final double scanProgress;
  final String? scanningTool;
  final int detected;
  final int total;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            colors.brandGradientStart.withAlpha(36),
            colors.surface,
            colors.brandGradientEnd.withAlpha(18),
          ],
          stops: const <double>[0, 0.55, 1],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.borderStrong),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: colors.surfaceOverlay,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: colors.borderStrong),
                      ),
                      child: Text(
                        'LOCAL ENVIRONMENT',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 9,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(
                      label: isScanning ? 'Scanning' : 'Ready',
                      tone: isScanning ? BadgeTone.info : BadgeTone.success,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Your development environment, under control',
                  style: theme.textTheme.headlineSmall?.copyWith(fontSize: 24),
                ),
                const SizedBox(height: 6),
                Text(
                  isScanning
                      ? 'Detecting ${scanningTool ?? 'tools'}…'
                      : '$detected of $total catalogue entries detected on this machine. '
                          'DevPilot reads real installations from PATH, registry and vendor folders.',
                  style: theme.textTheme.bodyMedium,
                ),
                if (isScanning) ...<Widget>[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: scanProgress == 0 ? null : scanProgress,
                      minHeight: 4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 20),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              FilledButton.icon(
                onPressed: isScanning ? null : onScan,
                icon: Icon(
                  isScanning ? Icons.hourglass_top_rounded : Icons.radar_rounded,
                  size: 18,
                ),
                label: Text(isScanning ? 'Scanning…' : 'Run detection scan'),
              ),
              const SizedBox(height: 10),
              Text(
                'Ctrl+F to search the catalogue',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({
    required this.diagnostics,
    required this.onOpen,
    required this.onRerun,
  });

  final AsyncValue<DiagnosticsReport> diagnostics;
  final VoidCallback onOpen;
  final VoidCallback onRerun;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return SurfaceCard(
      child: diagnostics.when(
        data: (report) {
          final score = report.healthScore;
          final color = score >= 90
              ? colors.success
              : score >= 70
                  ? colors.warning
                  : colors.danger;
          return Row(
            children: <Widget>[
              SizedBox(
                width: 66,
                height: 66,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    SizedBox(
                      width: 66,
                      height: 66,
                      child: CircularProgressIndicator(
                        value: score / 100,
                        strokeWidth: 6,
                        backgroundColor: colors.surfaceOverlay,
                        color: color,
                      ),
                    ),
                    Text(
                      '$score',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Environment health', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      '${report.checksRun} checks · ${report.errorCount} problems · '
                      '${report.warningCount} warnings',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (report.findings.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        report.findings.first.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  OutlinedButton(
                    onPressed: onOpen,
                    child: const Text('Open diagnostics'),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: onRerun,
                    icon: const Icon(Icons.refresh_rounded, size: 15),
                    label: const Text('Re-run'),
                  ),
                ],
              ),
            ],
          );
        },
        loading: () => const Row(
          children: <Widget>[
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 12),
            Text('Running diagnostics…'),
          ],
        ),
        error: (error, _) => Row(
          children: <Widget>[
            Icon(Icons.warning_amber_rounded, color: colors.warning),
            const SizedBox(width: 10),
            Expanded(child: Text('Diagnostics failed: $error', style: theme.textTheme.bodySmall)),
            TextButton(onPressed: onRerun, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _CategoryGroup {
  const _CategoryGroup({
    required this.label,
    required this.category,
    required this.overviews,
    required this.accent,
  });

  final String label;
  final ToolCategory category;
  final List<ToolOverview> overviews;
  final Color accent;
}

class _CategoryBreakdown extends StatelessWidget {
  const _CategoryBreakdown({required this.groups});

  final List<_CategoryGroup> groups;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final segments = <DistributionSegment>[
      for (final group in groups)
        DistributionSegment(
          label: group.label,
          value: group.overviews.where((o) => o.isDetected).length.toDouble(),
          color: group.accent,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DistributionBar(segments: segments, height: 10),
        const SizedBox(height: 16),
        for (final group in groups)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: <Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: group.accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(group.label, style: theme.textTheme.bodyMedium),
                ),
                Text(
                  '${group.overviews.where((o) => o.isDetected).length} / ${group.overviews.length}',
                  style: theme.textTheme.mono(size: 11.5, color: colors.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DownloadActivityCard extends StatelessWidget {
  const _DownloadActivityCard({required this.activeJobs, required this.onOpen});

  final int activeJobs;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return SurfaceCard(
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: activeJobs > 0 ? colors.brandMuted : colors.surfaceOverlay,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colors.border),
            ),
            child: Icon(
              activeJobs > 0 ? Icons.cloud_download_rounded : Icons.cloud_done_rounded,
              size: 19,
              color: activeJobs > 0 ? colors.brand : colors.textMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Installation activity', style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  activeJobs == 0
                      ? 'No downloads or installs running.'
                      : '$activeJobs job${activeJobs == 1 ? '' : 's'} in progress.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          TextButton(onPressed: onOpen, child: const Text('Queue')),
        ],
      ),
    );
  }
}

class _SystemSummaryCard extends StatelessWidget {
  const _SystemSummaryCard({required this.summary});

  final AsyncValue<SystemSummary> summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SectionHeader(
            title: 'System environment',
            icon: Icons.computer_rounded,
          ),
          summary.when(
            data: (value) => Column(
              children: <Widget>[
                _SummaryRow(label: 'Host', value: value.hostname),
                _SummaryRow(label: 'User', value: value.userName),
                _SummaryRow(label: 'Platform', value: '${value.operatingSystem} · ${value.architecture}'),
                _SummaryRow(label: 'User PATH entries', value: '${value.pathEntryCount}'),
                _SummaryRow(
                  label: 'Duplicate PATH',
                  value: '${value.duplicatePathCount}',
                  tone: value.duplicatePathCount > 0 ? colors.warning : colors.success,
                ),
                _SummaryRow(
                  label: 'Missing PATH',
                  value: '${value.missingPathCount}',
                  tone: value.missingPathCount > 0 ? colors.warning : colors.success,
                ),
                _SummaryRow(label: 'User variables', value: '${value.userVariableCount}'),
                if (value.devPilotRoot != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SelectableText(
                      value.devPilotRoot!,
                      style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                    ),
                  ),
              ],
            ),
            loading: () => const LinearProgressIndicator(minHeight: 2),
            error: (error, _) => Text('Unavailable: $error', style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value, this.tone});

  final String label;
  final String value;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          Text(
            value,
            style: theme.textTheme.mono(size: 11.5, color: tone ?? colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.onNavigate});

  final void Function(AppSection section) onNavigate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final actions = <(String, IconData, AppSection)>[
      ('Manage versions', Icons.swap_vert_rounded, AppSection.versionManager),
      ('Environment variables', Icons.tune_rounded, AppSection.environmentVariables),
      ('Project profiles', Icons.workspaces_rounded, AppSection.projectProfiles),
      ('Package managers', Icons.inventory_2_rounded, AppSection.packageManagers),
    ];
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SectionHeader(title: 'Quick actions', icon: Icons.bolt_rounded),
          for (final action in actions)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onNavigate(action.$3),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                  child: Row(
                    children: <Widget>[
                      Icon(action.$2, size: 16, color: colors.textSecondary),
                      const SizedBox(width: 10),
                      Expanded(child: Text(action.$1, style: theme.textTheme.bodyMedium)),
                      Icon(Icons.chevron_right_rounded, size: 16, color: colors.textMuted),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LiveLogTail extends ConsumerWidget {
  const _LiveLogTail();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(activityProvider);
    final theme = Theme.of(context);
    return activity.when(
      data: (entries) => ActivityLogPreview(entries: entries),
      loading: () => const LinearProgressIndicator(minHeight: 2),
      error: (error, _) => Text('Unavailable: $error', style: theme.textTheme.bodySmall),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.dangerSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.danger.withAlpha(80)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline_rounded, color: colors.danger, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
