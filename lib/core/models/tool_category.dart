/// Categories shared by manifests, the database and the navigation.

import 'package:flutter/material.dart';

/// The top-level kinds of software DevPilot understands.
enum ToolCategory {
  language('language', 'Programming Language', Icons.code_rounded),
  framework('framework', 'Framework', Icons.web_asset_rounded),
  sdk('sdk', 'SDK', Icons.developer_board_rounded),
  runtime('runtime', 'Runtime', Icons.memory_rounded),
  packageManager('package_manager', 'Package Manager', Icons.inventory_2_outlined),
  developerTool('developer_tool', 'Developer Tool', Icons.build_circle_outlined);

  const ToolCategory(this.id, this.label, this.icon);

  /// Stable identifier used in JSON manifests and SQLite rows.
  final String id;

  /// Human readable label.
  final String label;

  /// Icon used in the UI when no tool-specific icon is available.
  final IconData icon;

  /// Parses [value] into a category, returning `null` when unknown.
  static ToolCategory? tryParse(String? value) {
    if (value == null) return null;
    final normalized = value.trim().toLowerCase().replaceAll('-', '_');
    for (final category in ToolCategory.values) {
      if (category.id == normalized) return category;
    }
    return null;
  }

  /// Category owning a navigation section, used to route lists.
  bool get isVersionManageable =>
      this == ToolCategory.language ||
      this == ToolCategory.sdk ||
      this == ToolCategory.runtime;

  /// Category supports runtime environment probing (executable spawning).
  bool get isRunnable => this != ToolCategory.developerTool;
}
