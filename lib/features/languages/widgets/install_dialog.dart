/// Installation dialog: provider selection, version entry, live progress and a
/// verification summary.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/services/installation_coordinator.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// Opens the installation flow for [manifest].
class InstallDialog extends ConsumerStatefulWidget {
  const InstallDialog({super.key, required this.manifest, this.initialVersion});

  final ToolManifest manifest;
  final String? initialVersion;

  @override
  ConsumerState<InstallDialog> createState() => _InstallDialogState();
}

class _InstallDialogState extends ConsumerState<InstallDialog> {
  late InstallationProvider? _provider;
  late final TextEditingController _versionController;
  bool _running = false;
  bool _allowUnverified = false;
  double _progress = 0;
  String _phase = 'idle';
  final List<String> _logLines = <String>[];
  String? _jobId;
  InstallOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    final providers = widget.manifest.providers;
    _provider = providers.isEmpty ? null : providers.first;
    _versionController = TextEditingController(text: widget.initialVersion ?? '');
  }

  @override
  void dispose() {
    _versionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final manifest = widget.manifest;
    final provider = _provider;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 720),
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
                      'Install ${manifest.name}',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: _running ? null : () => Navigator.of(context).pop(_outcome?.success == true),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Choose a provider. DevPilot passes an argument vector to the provider, '
                'streams the log here and verifies the result before reporting success.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text('Provider', style: theme.textTheme.labelMedium),
                      const SizedBox(height: 6),
                      for (final candidate in manifest.providers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: _ProviderTile(
                            provider: candidate,
                            selected: candidate.id == provider?.id,
                            enabled: !_running,
                            onTap: () => setState(() => _provider = candidate),
                          ),
                        ),
                      if (provider != null && provider.isArchive) ...<Widget>[
                        const SizedBox(height: 10),
                        Text('Version', style: theme.textTheme.labelMedium),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _versionController,
                          enabled: !_running,
                          decoration: InputDecoration(
                            hintText: _versionHint(manifest.id),
                            helperText: 'Exact release version from the vendor archive '
                                '(${provider.archiveKind ?? 'zip'})',
                          ),
                        ),
                        if (provider.checksumUrlTemplate == null) ...<Widget>[
                          const SizedBox(height: 8),
                          CheckboxListTile(
                            value: _allowUnverified,
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            onChanged: _running ? null : (value) => setState(() => _allowUnverified = value ?? false),
                            title: Text(
                              'Install without a published checksum',
                              style: theme.textTheme.bodyMedium,
                            ),
                            subtitle: Text(
                              'This provider does not publish a checksum DevPilot can verify. '
                              'Only continue if you trust the download source.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 12),
                      if (provider != null)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.codeBackground,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Icon(Icons.info_outline_rounded, size: 13, color: colors.textMuted),
                                  const SizedBox(width: 6),
                                  Text('What will run', style: theme.textTheme.labelSmall),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SelectableText(
                                _commandPreview(provider),
                                style: theme.textTheme.mono(size: 11, color: colors.textSecondary),
                              ),
                              if (provider.requiresElevation) ...<Widget>[
                                const SizedBox(height: 6),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.shield_outlined, size: 12, color: colors.warning),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Requires an elevated session. '
                                        'If the provider fails with access denied, restart DevPilot '
                                        'as administrator.',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      if (_running || _logLines.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 14),
                        Row(
                          children: <Widget>[
                            Text('Progress', style: theme.textTheme.labelMedium),
                            const Spacer(),
                            StatusBadge(label: _phase, tone: _phaseTone()),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: _phase == 'completed' || _phase == 'failed'
                                ? (_outcome?.success == true ? 1 : 0)
                                : (_progress == 0 ? null : _progress),
                            minHeight: 5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          height: 150,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colors.codeBackground,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colors.border),
                          ),
                          child: ListView(
                            reverse: true,
                            children: <Widget>[
                              for (final line in _logLines.reversed.take(200))
                                Text(
                                  line,
                                  style: theme.textTheme.mono(
                                    size: 10.5,
                                    color: colors.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (_outcome != null) ...<Widget>[
                        const SizedBox(height: 12),
                        _OutcomeCard(outcome: _outcome!),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  if (_running)
                    OutlinedButton.icon(
                      onPressed: () {
                        final jobId = _jobId;
                        if (jobId != null) {
                          ref.read(containerProvider).downloadQueue.cancel(jobId);
                        }
                        setState(() => _phase = 'cancelling');
                      },
                      icon: const Icon(Icons.stop_circle_outlined, size: 16),
                      label: const Text('Cancel'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(_outcome?.success == true),
                    child: Text(_outcome == null ? 'Close' : 'Done'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _running || provider == null || _outcome?.success == true
                        ? null
                        : _start,
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: Text(_outcome?.success == true ? 'Installed' : 'Install'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _versionHint(String toolId) {
    switch (toolId) {
      case 'nodejs':
        return 'e.g. 22.11.0';
      default:
        return 'e.g. 1.24.3';
    }
  }

  String _commandPreview(InstallationProvider provider) {
    if (provider.isArchive) {
      final version = _versionController.text.isEmpty ? '<version>' : _versionController.text;
      final url = (provider.downloadUrlTemplate ?? '')
          .replaceAll('{version}', version)
          .replaceAll('{arch}', 'x64')
          .replaceAll('{ext}', provider.archiveKind ?? 'zip');
      return 'Invoke-WebRequest → $url\n'
          'Verify SHA-256 → Extract-Archive → ${provider.verificationExecutable ?? 'verify'}';
    }
    final manager = provider.packageManager ?? provider.kind;
    switch (manager) {
      case 'winget':
        return '$manager install --id ${provider.packageId} --exact --source winget';
      case 'choco':
        return '$manager install ${provider.packageId} --yes --no-progress';
      case 'scoop':
        return '$manager install ${provider.packageId}';
      default:
        return '$manager install ${provider.packageId}';
    }
  }

  BadgeTone _phaseTone() {
    switch (_phase) {
      case 'completed':
        return BadgeTone.success;
      case 'failed':
        return BadgeTone.danger;
      case 'cancelled':
        return BadgeTone.warning;
      case 'verifying':
        return BadgeTone.info;
      default:
        return BadgeTone.info;
    }
  }

  Future<void> _start() async {
    final provider = _provider;
    if (provider == null) return;
    if (provider.isArchive && _versionController.text.trim().isEmpty) {
      setState(() {
        _phase = 'failed';
        _logLines.add('Enter a version to install from the vendor archive.');
      });
      return;
    }
    setState(() {
      _running = true;
      _phase = 'starting';
      _progress = 0;
      _outcome = null;
      _logLines.clear();
    });
    final container = ref.read(containerProvider);
    final jobId = container.downloadQueue.enqueueInstall(
      toolId: widget.manifest.id,
      toolName: widget.manifest.name,
      providerId: provider.id,
      version: provider.isArchive ? _versionController.text.trim() : null,
      allowUnverifiedChecksum: _allowUnverified,
    );
    setState(() => _jobId = jobId);

    // Mirror the queue state for this job into the dialog until it finishes.
    final subscription = container.downloadQueue.updates.listen((jobs) {
      if (!mounted) return;
      final matching = jobs.where((j) => j.id == jobId).toList();
      if (matching.isEmpty) return;
      final active = matching.first;
      setState(() {
        _phase = active.status.id;
        _progress = active.progress;
        final message = active.message;
        if (message != null && message.isNotEmpty && (_logLines.isEmpty || _logLines.last != message)) {
          _logLines.add(message);
        }
      });
      if (active.status.isTerminal) {
        setState(() {
          _running = false;
          _outcome = InstallOutcome(
            success: active.status == DownloadStatus.completed,
            toolId: widget.manifest.id,
            providerId: provider.id,
            message: active.errorMessage ?? active.message ?? active.status.label,
            logPath: active.logPath,
            verified: active.status == DownloadStatus.completed,
          );
        });
        ref.read(catalogueProvider.notifier).refresh();
      }
    });
    // The listener detaches itself once the job reaches a terminal state; also
    // guard against the dialog being closed mid-install.
    _jobSubscription?.cancel();
    _jobSubscription = _GuardedSubscription(subscription, () => _running, () {
      if (mounted) setState(() {});
    });
  }

  _GuardedSubscription? _jobSubscription;

  @override
  void deactivate() {
    _jobSubscription?.cancelIfFinished();
    super.deactivate();
  }
}

/// Cancels an underlying subscription once the job is terminal.
class _GuardedSubscription {
  _GuardedSubscription(this._subscription, this._isRunning, this._onDetached);

  final StreamSubscription<List<DownloadJob>> _subscription;
  final bool Function() _isRunning;
  final void Function() _onDetached;

  void cancelIfFinished() {
    if (!_isRunning()) {
      _subscription.cancel();
    }
  }

  Future<void> cancel() => _subscription.cancel();
}

class _ProviderTile extends StatelessWidget {
  const _ProviderTile({
    required this.provider,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final InstallationProvider provider;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? colors.brandMuted : colors.surfaceOverlay,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected ? colors.brand.withAlpha(120) : colors.border,
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
              size: 16,
              color: selected ? colors.brand : colors.textMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(provider.label, style: theme.textTheme.bodyMedium),
                  if (provider.packageId != null)
                    Text(
                      provider.packageId!,
                      style: theme.textTheme.mono(size: 10.5, color: colors.textMuted),
                    ),
                ],
              ),
            ),
            if (provider.requiresElevation)
              const StatusBadge(label: 'admin', tone: BadgeTone.warning, dense: true),
            const SizedBox(width: 6),
            StatusBadge(label: provider.kind, tone: BadgeTone.neutral, dense: true),
          ],
        ),
      ),
    );
  }
}

class _OutcomeCard extends StatelessWidget {
  const _OutcomeCard({required this.outcome});

  final InstallOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final success = outcome.success;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: success ? colors.successSurface : colors.dangerSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: (success ? colors.success : colors.danger).withAlpha(80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                success ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                size: 16,
                color: success ? colors.success : colors.danger,
              ),
              const SizedBox(width: 8),
              Text(
                success ? 'Installation complete' : 'Installation did not complete',
                style: theme.textTheme.titleSmall,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(outcome.message, style: theme.textTheme.bodySmall),
          if (outcome.logPath != null) ...<Widget>[
            const SizedBox(height: 6),
            SelectableText(
              'Log: ${outcome.logPath}',
              style: theme.textTheme.mono(size: 10, color: colors.textMuted),
            ),
          ],
          if (outcome.requiresElevation) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              'Tip: restart DevPilot as administrator for providers that need machine-wide access.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
