/// Developer tools screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/shared/components/tool_browser.dart';
import 'package:devpilot/shared/themes/app_colors.dart';

/// Editors, IDEs, CLIs and build tooling.
class DeveloperToolsScreen extends ConsumerWidget {
  const DeveloperToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final catalogue = ref.watch(catalogueProvider);
    final tools = catalogue.snapshot.byCategory(ToolCategory.developerTool);
    final detected = tools.where((t) => t.isDetected).length;

    return ToolBrowser(
      categories: const <ToolCategory>{ToolCategory.developerTool},
      emptyTitle: 'No developer tools match the filter',
      emptyMessage: 'Clear the filter to view every editor, IDE and CLI in the catalogue.',
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Developer tools',
                  style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                ),
              ),
              Text(
                '$detected of ${tools.length} detected',
                style: theme.textTheme.labelSmall?.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Detected versions and executable locations for editors, IDEs, version managers '
            'and build tools. System-wide applications are never removed by DevPilot.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}
