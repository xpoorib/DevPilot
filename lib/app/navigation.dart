/// Navigation model for the sidebar and routing.
library;

import 'package:flutter/material.dart';

import 'package:devpilot/core/models/tool_category.dart';

/// Every top-level destination in DevPilot.
enum AppSection {
  dashboard('dashboard', 'Dashboard', Icons.space_dashboard_outlined, Icons.space_dashboard_rounded),
  languages('languages', 'Languages', Icons.code_outlined, Icons.code_rounded),
  frameworks('frameworks', 'Frameworks', Icons.web_asset_outlined, Icons.web_asset_rounded),
  sdksRuntimes('sdks', 'SDKs & Runtimes', Icons.developer_board_outlined, Icons.developer_board_rounded),
  packageManagers('package-managers', 'Package Managers', Icons.inventory_2_outlined, Icons.inventory_2_rounded),
  developerTools('tools', 'Developer Tools', Icons.build_circle_outlined, Icons.build_circle_rounded),
  versionManager('versions', 'Version Manager', Icons.swap_vert_circle_outlined, Icons.swap_vert_circle_rounded),
  environmentVariables('environment', 'Environment Variables', Icons.tune_outlined, Icons.tune_rounded),
  projectProfiles('profiles', 'Project Profiles', Icons.workspaces_outline, Icons.workspaces_rounded),
  diagnostics('diagnostics', 'Diagnostics', Icons.health_and_safety_outlined, Icons.health_and_safety_rounded),
  downloads('downloads', 'Downloads', Icons.download_outlined, Icons.download_rounded),
  activityLogs('activity', 'Activity Logs', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
  settings('settings', 'Settings', Icons.settings_outlined, Icons.settings_rounded);

  const AppSection(this.id, this.label, this.icon, this.selectedIcon);

  /// Route/segment id used in URLs and navigation.
  final String id;

  /// Sidebar label.
  final String label;

  final IconData icon;
  final IconData selectedIcon;

  /// Resolves an id back to a section (falls back to the dashboard).
  static AppSection fromId(String? id) {
    for (final section in AppSection.values) {
      if (section.id == id) return section;
    }
    return AppSection.dashboard;
  }

  /// The navigation section that lists tools of [category].
  static AppSection forCategory(ToolCategory category) {
    switch (category) {
      case ToolCategory.language:
        return AppSection.languages;
      case ToolCategory.framework:
        return AppSection.frameworks;
      case ToolCategory.sdk:
      case ToolCategory.runtime:
        return AppSection.sdksRuntimes;
      case ToolCategory.packageManager:
        return AppSection.packageManagers;
      case ToolCategory.developerTool:
        return AppSection.developerTools;
    }
  }

  /// Sections shown in the main navigation group.
  static const List<AppSection> primary = <AppSection>[
    AppSection.dashboard,
    AppSection.languages,
    AppSection.frameworks,
    AppSection.sdksRuntimes,
    AppSection.packageManagers,
    AppSection.developerTools,
    AppSection.versionManager,
    AppSection.environmentVariables,
    AppSection.projectProfiles,
  ];

  /// Sections shown under "Operations".
  static const List<AppSection> secondary = <AppSection>[
    AppSection.diagnostics,
    AppSection.downloads,
    AppSection.activityLogs,
  ];

  /// Sections shown at the bottom.
  static const List<AppSection> footer = <AppSection>[AppSection.settings];
}

/// A typed argument for a detail route, e.g. `/languages/python`.
class SectionRouteArgs {
  const SectionRouteArgs({this.toolId, this.frameworkId, this.categoryFilter});

  final String? toolId;
  final String? frameworkId;
  final String? categoryFilter;
}
