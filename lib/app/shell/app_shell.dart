/// The application shell: sidebar + content area.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/navigation.dart';
import 'package:devpilot/app/providers.dart';
import 'package:devpilot/app/shell/sidebar.dart';
import 'package:devpilot/app/shell/top_bar.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/features/activity_logs/activity_logs_screen.dart';
import 'package:devpilot/features/dashboard/dashboard_screen.dart';
import 'package:devpilot/features/developer_tools/developer_tools_screen.dart';
import 'package:devpilot/features/diagnostics/diagnostics_screen.dart';
import 'package:devpilot/features/downloads/downloads_screen.dart';
import 'package:devpilot/features/environment_variables/environment_screen.dart';
import 'package:devpilot/features/frameworks/frameworks_screen.dart';
import 'package:devpilot/features/languages/languages_screen.dart';
import 'package:devpilot/features/package_managers/package_managers_screen.dart';
import 'package:devpilot/features/project_profiles/profiles_screen.dart';
import 'package:devpilot/features/sdks/sdks_runtimes_screen.dart';
import 'package:devpilot/features/settings/settings_screen.dart';
import 'package:devpilot/features/version_manager/version_manager_screen.dart';

/// Root scaffold.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final section = ref.watch(selectedSectionProvider);

    return Scaffold(
      backgroundColor: colors.background,
      body: Row(
        children: <Widget>[
          const AppSidebar(),
          Expanded(
            child: Column(
              children: <Widget>[
                const AppTopBar(),
                Expanded(
                  child: ClipRect(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeIn,
                      layoutBuilder: (current, previous) => Stack(
                        fit: StackFit.expand,
                        children: <Widget>[...previous, if (current != null) current],
                      ),
                      child: KeyedSubtree(
                        key: ValueKey<AppSection>(section),
                        child: const _SectionHost(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHost extends ConsumerWidget {
  const _SectionHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(selectedSectionProvider);
    return switch (section) {
      AppSection.dashboard => const DashboardScreen(),
      AppSection.languages => const LanguagesScreen(),
      AppSection.frameworks => const FrameworksScreen(),
      AppSection.sdksRuntimes => const SdksRuntimesScreen(),
      AppSection.packageManagers => const PackageManagersScreen(),
      AppSection.developerTools => const DeveloperToolsScreen(),
      AppSection.versionManager => const VersionManagerScreen(),
      AppSection.environmentVariables => const EnvironmentScreen(),
      AppSection.projectProfiles => const ProfilesScreen(),
      AppSection.diagnostics => const DiagnosticsScreen(),
      AppSection.downloads => const DownloadsScreen(),
      AppSection.activityLogs => const ActivityLogsScreen(),
      AppSection.settings => const SettingsScreen(),
    };
  }
}

/// Standard scrollable page padding used by feature screens.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.children,
    this.maxWidth = 1500,
    this.padding = const EdgeInsets.fromLTRB(24, 20, 24, 28),
    this.controller,
  });

  final List<Widget> children;
  final double maxWidth;
  final EdgeInsetsGeometry padding;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: controller,
      padding: padding,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}
