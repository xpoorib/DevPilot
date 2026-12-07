/// Settings: appearance, scanning, installation safety and local data.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

/// The settings screen.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final SettingsRepository _settings;

  @override
  void initState() {
    super.initState();
    _settings = ref.read(settingsRepositoryProvider);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final ui = ref.watch(uiSettingsProvider);
    final uiNotifier = ref.read(uiSettingsProvider.notifier);
    final container = ref.watch(containerProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Settings', style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22)),
              const SizedBox(height: 4),
              Text(
                'Every value here is persisted in the local SQLite database. No account, no '
                'telemetry, nothing leaves your machine.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              SurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SectionHeader(title: 'Appearance', icon: Icons.palette_outlined),
                    _settingRow(
                      title: 'Theme',
                      description: 'Dark is the default; the light theme uses the same tokens.',
                      trailing: SegmentedButton<ThemeMode>(
                        segments: const <ButtonSegment<ThemeMode>>[
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.dark,
                            label: Text('Dark'),
                            icon: Icon(Icons.dark_mode_outlined, size: 15),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.light,
                            label: Text('Light'),
                            icon: Icon(Icons.light_mode_outlined, size: 15),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.system,
                            label: Text('System'),
                            icon: Icon(Icons.brightness_auto_outlined, size: 15),
                          ),
                        ],
                        selected: <ThemeMode>{ui.themeMode},
                        onSelectionChanged: (selection) =>
                            uiNotifier.setThemeMode(selection.first),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _settingRow(
                      title: 'Density',
                      description: 'Comfortable spacing, or compact rows for smaller screens.',
                      trailing: SegmentedButton<UiDensity>(
                        segments: <ButtonSegment<UiDensity>>[
                          for (final density in UiDensity.values)
                            ButtonSegment<UiDensity>(
                              value: density,
                              label: Text(density.label),
                            ),
                        ],
                        selected: <UiDensity>{ui.density},
                        onSelectionChanged: (selection) =>
                            uiNotifier.setDensity(selection.first),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _settingRow(
                      title: 'Reduce motion',
                      description: 'Disables non-essential transitions and hero animations.',
                      trailing: Switch(
                        value: ui.reduceMotion,
                        onChanged: uiNotifier.setReduceMotion,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SectionHeader(title: 'Detection', icon: Icons.radar_rounded),
                    _BoolSetting(
                      repository: _settings,
                      setting: SettingKey.autoDetectOnStartup,
                      title: 'Scan tools on startup',
                      description:
                          'Runs a full detection pass when DevPilot starts. Disable to start faster '
                          'and scan manually from the top bar.',
                      onChanged: () => setState(() {}),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SectionHeader(title: 'Installation safety', icon: Icons.shield_outlined),
                    _BoolSetting(
                      repository: _settings,
                      setting: SettingKey.confirmDestructive,
                      title: 'Confirm destructive operations',
                      description:
                          'Requires an explicit confirmation for uninstall, PATH changes and system '
                          'scope edits. Recommended.',
                      onChanged: () => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _BoolSetting(
                      repository: _settings,
                      setting: SettingKey.requireChecksums,
                      title: 'Require checksums for archive installs',
                      description:
                          'Blocks archive installation when no published SHA-256 is available unless '
                          'you opt in per install. Recommended.',
                      onChanged: () => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    _settingRow(
                      title: 'Parallel downloads',
                      description: 'Maximum simultaneously running jobs in the download centre.',
                      trailing: DropdownButton<int>(
                        value: _settings.getInt(SettingKey.downloadConcurrency).clamp(1, 4).toInt(),
                        items: <DropdownMenuItem<int>>[
                          for (final value in <int>[1, 2, 3, 4])
                            DropdownMenuItem<int>(value: value, child: Text('$value')),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          _settings.setInt(SettingKey.downloadConcurrency, value);
                          setState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    _settingRow(
                      title: 'Preferred package manager',
                      description:
                          'Preselected provider when a tool supports several. Availability is still '
                          'probed before use.',
                      trailing: DropdownButton<String>(
                        value: _settings.getString(SettingKey.defaultProvider),
                        items: <DropdownMenuItem<String>>[
                          for (final id in const <String>[
                            'winget',
                            'choco',
                            'scoop',
                            'npm',
                            'pnpm',
                            'yarn',
                            'pip',
                            'uv',
                            'poetry',
                            'composer',
                            'cargo',
                            'nuget',
                            'maven',
                            'gradle',
                          ])
                            DropdownMenuItem<String>(value: id, child: Text(id)),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          _settings.setString(SettingKey.defaultProvider, value);
                          setState(() {});
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SectionHeader(title: 'Storage & data', icon: Icons.storage_outlined),
                    _settingRow(
                      title: 'Data directory',
                      description: 'Database, logs and DevPilot-managed tool folders live here.',
                      trailing: OutlinedButton.icon(
                        onPressed: () => _openFolder(container.rootPath),
                        icon: const Icon(Icons.folder_open_outlined, size: 15),
                        label: const Text('Open'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SelectableText(
                      container.rootPath,
                      style: theme.textTheme.mono(size: 11, color: colors.textMuted),
                    ),
                    const Divider(height: 26),
                    _settingRow(
                      title: 'Retention',
                      description:
                          'Activity log entries older than this are pruned on startup; installation '
                          'history is kept longer for auditing.',
                      trailing: DropdownButton<int>(
                        value: _settings.getInt(SettingKey.logRetentionDays).clamp(30, 365).toInt(),
                        items: <DropdownMenuItem<int>>[
                          for (final value in <int>[30, 90, 180, 365])
                            DropdownMenuItem<int>(
                              value: value,
                              child: Text('$value days'),
                            ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          _settings.setInt(SettingKey.logRetentionDays, value);
                          setState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    _settingRow(
                      title: 'Export a support bundle',
                      description:
                          'Zips settings, manifests and the database. Secrets and process logs are '
                          'excluded. Nothing is uploaded.',
                      trailing: OutlinedButton.icon(
                        onPressed: _exportSupportBundle,
                        icon: const Icon(Icons.archive_outlined, size: 15),
                        label: const Text('Export'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SectionHeader(title: 'Privacy', icon: Icons.lock_outline_rounded),
                    _settingRow(
                      title: 'Telemetry',
                      description:
                          'Reserved for a future opt-in crash reporter. Disabled and inert; the app '
                          'never phones home.',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const StatusBadge(label: 'disabled', tone: BadgeTone.neutral, dense: true),
                          const SizedBox(width: 8),
                          Switch(
                            value: _settings.getBool(SettingKey.telemetryEnabled),
                            onChanged: null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SectionHeader(title: 'About', icon: Icons.info_outline_rounded),
                    Text(
                      'DevPilot is a local-first Flutter desktop application. Tool metadata comes '
                      'from validated JSON manifests; installation uses the official provider for '
                      'each ecosystem, and every operation is logged.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Flutter · SQLite (sqlite3 FFI) · Windows PowerShell integration',
                      style: theme.textTheme.mono(size: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingRow({
    required String title,
    required String description,
    required Widget trailing,
  }) {
    final theme = Theme.of(context);
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: theme.textTheme.titleSmall?.copyWith(fontSize: 13)),
              const SizedBox(height: 2),
              Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 20),
        trailing,
      ],
    );
  }

  Future<void> _openFolder(String path) async {
    final messenger = ScaffoldMessenger.of(context);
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

  Future<void> _exportSupportBundle() async {
    final messenger = ScaffoldMessenger.of(context);
    final container = ref.read(containerProvider);
    try {
      final path = await container.exportSupportBundle();
      messenger.showSnackBar(SnackBar(content: Text('Support bundle written to $path')));
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $error')));
    }
  }
}

class _BoolSetting extends StatelessWidget {
  const _BoolSetting({
    required this.repository,
    required this.setting,
    required this.title,
    required this.description,
    required this.onChanged,
  });

  final SettingsRepository repository;
  final SettingKey setting;
  final String title;
  final String description;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: theme.textTheme.titleSmall?.copyWith(fontSize: 13)),
              const SizedBox(height: 2),
              Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 20),
        Switch(
          value: repository.getBool(setting),
          onChanged: (value) {
            repository.setBool(setting, value);
            onChanged();
          },
        ),
      ],
    );
  }
}
