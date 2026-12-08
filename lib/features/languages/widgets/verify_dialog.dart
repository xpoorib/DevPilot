/// Verification dialog: re-runs each installation's executable and reports the
/// detected version next to the recorded one.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/services/process_runner.dart';
import 'package:devpilot/core/utilities/version_comparator.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// Verifies the installations of a tool.
class VerifyDialog extends ConsumerStatefulWidget {
  const VerifyDialog({
    super.key,
    required this.manifest,
    required this.installations,
  });

  final ToolManifest manifest;
  final List<ToolInstallation> installations;

  @override
  ConsumerState<VerifyDialog> createState() => _VerifyDialogState();
}

class _VerificationRecord {
  const _VerificationRecord({
    required this.installation,
    required this.passed,
    required this.message,
    this.observedVersion,
    this.observedOutput,
  });

  final ToolInstallation installation;
  final bool passed;
  final String message;
  final String? observedVersion;
  final String? observedOutput;

  bool get versionMatches =>
      observedVersion != null && compareVersionStrings(observedVersion!, installation.version) == 0;
}

class _VerifyDialogState extends ConsumerState<VerifyDialog> {
  bool _running = true;
  final List<_VerificationRecord> _records = <_VerificationRecord>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _records.clear();
    });
    final container = ref.read(containerProvider);
    final manifest = widget.manifest;
    final arguments = manifest.versionCommand ?? const <String>['--version'];
    for (final installation in widget.installations) {
      final executable = installation.executablePath ?? installation.installPath;
      if (executable == null || executable.isEmpty) {
        _records.add(
          _VerificationRecord(
            installation: installation,
            passed: false,
            message: 'No executable is recorded for this installation.',
          ),
        );
        continue;
      }
      if (!File(executable).existsSync()) {
        _records.add(
          _VerificationRecord(
            installation: installation,
            passed: false,
            message: 'The recorded executable no longer exists on disk.',
          ),
        );
        continue;
      }
      try {
        final result = await container.processRunner.run(
          ProcessSpec(
            executable: executable,
            arguments: arguments,
            timeout: const Duration(seconds: 20),
          ),
        );
        final output = '${result.stdout}\n${result.stderr}'.trim();
        final pattern = manifest.versionPattern;
        String? observed;
        if (pattern != null) {
          final match = RegExp(pattern, multiLine: true).firstMatch(output);
          if (match != null) {
            observed = (match.groupCount >= 2 ? match.group(2) : match.group(1)) ?? match.group(0);
          }
        }
        observed ??= RegExp(r'\b(\d+\.\d+(?:\.\d+)?)\b').firstMatch(output)?.group(1);
        _records.add(
          _VerificationRecord(
            installation: installation,
            passed: !result.timedOut && result.exitCode >= 0,
            observedVersion: observed?.trim(),
            observedOutput: output.length > 800 ? '${output.substring(0, 800)}…' : output,
            message: result.timedOut
                ? 'The executable did not respond within 20 seconds.'
                : result.exitCode == 0
                    ? 'Executable responded successfully.'
                    : 'Executable exited with code ${result.exitCode}.',
          ),
        );
      } on Object catch (error) {
        _records.add(
          _VerificationRecord(
            installation: installation,
            passed: false,
            message: 'Could not run the executable: $error',
          ),
        );
      }
      if (mounted) setState(() {});
    }
    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final passed = _records.where((r) => r.passed).length;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 700),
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
                      'Verify ${widget.manifest.name}',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (_running)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    StatusBadge(
                      label: '$passed of ${_records.length} passed',
                      tone: passed == _records.length ? BadgeTone.success : BadgeTone.warning,
                    ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'DevPilot runs each executable with the arguments declared by the manifest '
                '(${widget.manifest.versionCommand?.join(' ') ?? '--version'}) and compares the '
                'reported version with the recorded one.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: <Widget>[
                    for (final record in _records)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceOverlay,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: (record.passed ? colors.success : colors.danger).withAlpha(70),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Icon(
                                  record.passed
                                      ? Icons.check_circle_rounded
                                      : Icons.error_outline_rounded,
                                  size: 15,
                                  color: record.passed ? colors.success : colors.danger,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  record.installation.version,
                                  style: theme.textTheme.mono(
                                    size: 12.5,
                                    weight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StatusBadge(
                                  label: record.versionMatches ? 'match' : 'mismatch',
                                  tone: record.versionMatches ? BadgeTone.success : BadgeTone.danger,
                                  dense: true,
                                ),
                                const Spacer(),
                                if (record.observedVersion != null)
                                  Text(
                                    'reports ${record.observedVersion}',
                                    style: theme.textTheme.mono(
                                      size: 11,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(record.message, style: theme.textTheme.bodySmall),
                            if (record.observedOutput != null && record.observedOutput!.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: colors.codeBackground,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: SelectableText(
                                  record.observedOutput!,
                                  style: theme.textTheme.mono(size: 10.5),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: _running ? null : _run,
                    child: const Text('Run again'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
