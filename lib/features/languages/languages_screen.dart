/// Programming languages screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/shared/components/tool_browser.dart';
import 'package:devpilot/shared/themes/app_colors.dart';

/// Lists every supported language with real detection state.
class LanguagesScreen extends ConsumerWidget {
  const LanguagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final catalogue = ref.watch(catalogueProvider);
    final languages = catalogue.snapshot.byCategory(ToolCategory.language);
    final detected = languages.where((l) => l.isDetected).length;

    return ToolBrowser(
      categories: const <ToolCategory>{ToolCategory.language},
      emptyTitle: 'No languages match the current filter',
      emptyMessage:
          'Adjust the filter or clear the search field to see the full language catalogue.',
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Programming languages',
                  style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                ),
              ),
              if (catalogue.isScanning)
                Text('scanning…', style: theme.textTheme.labelSmall)
              else
                Text(
                  '$detected of ${languages.length} detected',
                  style: theme.textTheme.labelSmall?.copyWith(color: colors.textSecondary),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'DevPilot reads versions from real executables, vendor folders and the Windows '
            'registry. Install operations use the provider shown in each tool panel.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}
