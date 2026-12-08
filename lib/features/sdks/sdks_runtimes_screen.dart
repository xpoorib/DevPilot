/// SDKs and runtimes screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/shared/components/tool_browser.dart';
import 'package:devpilot/shared/themes/app_colors.dart';

/// SDKs and runtimes, with version-aware management hints.
class SdksRuntimesScreen extends ConsumerWidget {
  const SdksRuntimesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final catalogue = ref.watch(catalogueProvider);
    final sdks = catalogue.snapshot.byCategory(ToolCategory.sdk);
    final runtimes = catalogue.snapshot.byCategory(ToolCategory.runtime);
    final detected = <ToolOverview>[...sdks, ...runtimes]
        .where((overview) => overview.isDetected)
        .length;

    return ToolBrowser(
      categories: const <ToolCategory>{ToolCategory.sdk, ToolCategory.runtime},
      emptyTitle: 'No SDKs or runtimes match the filter',
      emptyMessage: 'Clear the filter to view every SDK and runtime in the catalogue.',
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'SDKs & runtimes',
                  style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
                ),
              ),
              Text(
                '$detected of ${sdks.length + runtimes.length} detected',
                style: theme.textTheme.labelSmall?.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Version-aware management: multiple versions, active version display and '
            'tool-specific switching strategies. Tools that delegate versioning to a vendor '
            'manager (rustup, nvm, FVM, global.json) say so explicitly.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}
