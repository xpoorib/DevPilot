/// Diagnostics centre: real checks with user-confirmed, reversible repairs.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/diagnostics.dart';
import 'package:devpilot/app/navigation.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// The diagnostics centre.
class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  DiagnosticSeverity? _severityFilter;
  String? _categoryFilter;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final report = ref.watch(diagnosticsProvider);

    return report.when(
      loading: () => const _DiagnosticsLoading(),
      error: (error, _) => Center(
        child: Text('Diagnostics could not run: $error', style: theme.textTheme.bodyMedium),
      ),
      data: (data) {
        final categories = data.findings.map((f) => f.category).toSet().toList()..sort();
        final findings = data.findings
            .where((finding) =>
                (_severityFilter == null || finding.severity == _severityFilter) &&
                (_categoryFilter == null || finding.category == _categoryFilter))
            .toList(growable: false);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Diagnostics centre',
                          style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => ref.read(diagnosticsProvider.notifier).refresh(),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Run checks again'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      _ScoreCard(report: data),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            _CountTile(
                              label: 'checks',
                              value: '${data.checksRun}',
                              color: colors.textSecondary,
                            ),
                            _CountTile(
                              label: 'errors',
                              value: '${data.countBySeverity(DiagnosticSeverity.error) + data.countBySeverity(DiagnosticSeverity.critical)}',
                              color: colors.danger,
                              onTap: () => setState(
                                () => _severityFilter = DiagnosticSeverity.error,
                              ),
                            ),
                            _CountTile(
                              label: 'warnings',
                              value: '${data.warningCount}',
                              color: colors.warning,
                              onTap: () => setState(() {
                                _severityFilter = DiagnosticSeverity.warning;
                                _categoryFilter = null;
                              }),
                            ),
                            _CountTile(
                              label: 'infos',
                              value: '${data.countBySeverity(DiagnosticSeverity.info)}',
                              color: colors.info,
                              onTap: () => setState(() {
                                _severityFilter = DiagnosticSeverity.info;
                                _categoryFilter = null;
                              }),
                            ),
                            if (data.duration != null)
                              _CountTile(
                                label: 'duration',
                                value: '${data.duration!.inMilliseconds} ms',
                                color: colors.textMuted,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      _FilterChip(
                        label: 'All findings',
                        selected: _severityFilter == null && _categoryFilter == null,
                        onTap: () => setState(() {
                          _severityFilter = null;
                          _categoryFilter = null;
                        }),
                      ),
                      for (final category in categories) ...<Widget>[
                        const SizedBox(width: 6),
                        _FilterChip(
                          label: category,
                          selected: _categoryFilter == category,
                          onTap: () => setState(() {
                            _categoryFilter = category;
                            _severityFilter = null;
                          }),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: findings.isEmpty
                  ? EmptyState(
                      icon: Icons.verified_rounded,
                      title: 'No findings in this filter',
                      message: data.findings.isEmpty
                          ? 'All checks passed on this machine.'
                          : 'Switch back to "All findings" to see the full report.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                      itemCount: findings.length,
                      itemBuilder: (context, index) => _FindingCard(
                        finding: findings[index],
                        onRepaired: () => ref.read(diagnosticsProvider.notifier).refresh(),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _DiagnosticsLoading extends StatelessWidget {
  const _DiagnosticsLoading();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(height: 14),
          Text('Running local checks…', style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            'PATH analysis, installation integrity, provider availability and security checks.',
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.report});

  final DiagnosticsReport report;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final score = report.healthScore;
    final color = score >= 90 ? colors.success : (score >= 70 ? colors.warning : colors.danger);
    return Container(
      width: 210,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 54,
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                SizedBox(
                  width: 54,
                  height: 54,
                  child: CircularProgressIndicator(
                    value: score / 100,
                    strokeWidth: 5,
                    backgroundColor: colors.surfaceOverlay,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                ),
                Text(
                  '$score',
                  style: theme.textTheme.mono(
                    size: 15,
                    weight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Health score', style: theme.textTheme.labelSmall),
                const SizedBox(height: 3),
                Text(
                  score >= 90
                      ? 'Healthy'
                      : score >= 70
                          ? 'Needs attention'
                          : 'Action required',
                  style: theme.textTheme.titleSmall?.copyWith(color: color),
                ),
                const SizedBox(height: 2),
                Text(
                  '${report.errorCount} errors · ${report.warningCount} warnings',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({
    required this.label,
    required this.value,
    required this.color,
    this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              value,
              style: theme.textTheme.mono(size: 16, weight: FontWeight.w700, color: color),
            ),
            Text(label, style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? colors.brandMuted : colors.surfaceOverlay,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: selected ? colors.brand.withAlpha(100) : colors.border),
        ),
        child: Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            fontSize: 11,
            color: selected ? colors.brand : colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _FindingCard extends ConsumerStatefulWidget {
  const _FindingCard({required this.finding, required this.onRepaired});

  final DiagnosticFinding finding;
  final VoidCallback onRepaired;

  @override
  ConsumerState<_FindingCard> createState() => _FindingCardState();
}

class _FindingCardState extends ConsumerState<_FindingCard> {
  bool _expanded = false;
  bool _working = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final finding = widget.finding;
    final tone = switch (finding.severity) {
      DiagnosticSeverity.info => BadgeTone.info,
      DiagnosticSeverity.warning => BadgeTone.warning,
      DiagnosticSeverity.error => BadgeTone.danger,
      DiagnosticSeverity.critical => BadgeTone.danger,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    switch (finding.severity) {
                      DiagnosticSeverity.info => Icons.info_outline_rounded,
                      DiagnosticSeverity.warning => Icons.warning_amber_rounded,
                      DiagnosticSeverity.error => Icons.error_outline_rounded,
                      DiagnosticSeverity.critical => Icons.dangerous_outlined,
                    },
                    size: 18,
                    color: switch (finding.severity) {
                      DiagnosticSeverity.info => colors.info,
                      DiagnosticSeverity.warning => colors.warning,
                      DiagnosticSeverity.error || DiagnosticSeverity.critical => colors.danger,
                    },
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(finding.title, style: theme.textTheme.titleMedium),
                            ),
                            StatusBadge(
                              label: finding.severity.label,
                              tone: tone,
                              dense: true,
                            ),
                            const SizedBox(width: 6),
                            StatusBadge(
                              label: finding.category,
                              tone: BadgeTone.neutral,
                              dense: true,
                              showDot: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(finding.description, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    size: 18,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...<Widget>[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (finding.evidence.isNotEmpty) ...<Widget>[
                    Text('Evidence', style: theme.textTheme.labelSmall),
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.codeBackground,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          for (final line in finding.evidence)
                            SelectableText(
                              line,
                              style: theme.textTheme.mono(size: 11, color: colors.textSecondary),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (finding.repairs.isEmpty)
                    Text(
                      'This finding has no automatic repair. Follow the evidence above or refer '
                      'to the tool documentation.',
                      style: theme.textTheme.bodySmall,
                    )
                  else ...<Widget>[
                    Text('Available repairs', style: theme.textTheme.labelSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final repair in finding.repairs)
                          _RepairButton(
                            repair: repair,
                            busy: _working,
                            onPressed: () => _applyRepair(repair),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _applyRepair(RepairAction repair) async {
    final container = ref.read(containerProvider);
    final messenger = ScaffoldMessenger.of(context);

    // These repairs are navigation or detection flows rather than environment
    // rewrites; DiagnosticsService deliberately refuses them so the UI owns
    // the user-visible next step.
    switch (repair.kind) {
      case RepairKind.openDocumentation:
        final url = repair.payload['url'] as String?;
        if (url != null) {
          final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
          if (!opened) {
            messenger.showSnackBar(
              const SnackBar(content: Text('Could not open the documentation URL.')),
            );
          }
        }
        return;
      case RepairKind.redetectTool:
        final all = repair.payload['all'] == true;
        final toolId = (repair.payload['toolId'] as String?) ?? widget.finding.toolId;
        setState(() => _working = true);
        try {
          final notifier = ref.read(catalogueProvider.notifier);
          if (all || toolId == null) {
            await notifier.scanAll();
          } else {
            await notifier.rescanTool(toolId);
          }
          messenger.showSnackBar(
            const SnackBar(content: Text('Detection finished. Re-running diagnostics…')),
          );
          widget.onRepaired();
        } finally {
          if (mounted) setState(() => _working = false);
        }
        return;
      case RepairKind.installProvider:
        final toolId = repair.payload['toolId'] as String?;
        if (toolId != null) {
          final manifest = container.toolService.manifestFor(toolId);
          final category = manifest?.category ?? ToolCategory.developerTool;
          ref.read(selectedSectionProvider.notifier).state =
              AppSection.forCategory(category);
          ref.read(pendingToolSelectionProvider.notifier).state = toolId;
        }
        return;
      case RepairKind.reactivateManagedVersion:
      case RepairKind.addToUserPath:
      case RepairKind.deduplicatePath:
      case RepairKind.pruneMissingPathEntries:
        break;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(repair.label),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(repair.description, style: Theme.of(context).textTheme.bodyMedium),
              if (repair.isDestructive) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  'This repair modifies your environment. DevPilot creates a backup before '
                  'applying it, and you can restore it from Environment Variables → Backups.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (repair.requiresElevation) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  'This repair may require an elevated session. If it fails with an access '
                  'denied error, restart DevPilot as administrator.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Apply repair'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _working = true);
    try {
      final outcome = await container.diagnosticsService.applyRepair(repair);
      messenger.showSnackBar(SnackBar(content: Text(outcome.message)));
      if (outcome.success) widget.onRepaired();
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Repair failed: $error')));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }
}

class _RepairButton extends StatelessWidget {
  const _RepairButton({
    required this.repair,
    required this.busy,
    required this.onPressed,
  });

  final RepairAction repair;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    return OutlinedButton.icon(
      onPressed: busy ? null : onPressed,
      icon: Icon(
        repair.kind == RepairKind.openDocumentation
            ? Icons.open_in_new_rounded
            : Icons.build_circle_outlined,
        size: 15,
      ),
      label: Text(repair.label),
      style: OutlinedButton.styleFrom(
        foregroundColor: repair.isDestructive ? colors.warning : null,
        textStyle: theme.textTheme.labelMedium,
      ),
    );
  }
}
