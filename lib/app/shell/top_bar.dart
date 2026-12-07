/// Global top bar: breadcrumb, quick search and primary actions.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/navigation.dart';
import 'package:devpilot/app/providers.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/themes/app_colors.dart';

/// The persistent header above every section.
class AppTopBar extends ConsumerStatefulWidget {
  const AppTopBar({super.key, this.onSearchSubmitted});

  final ValueChanged<String>? onSearchSubmitted;

  @override
  ConsumerState<AppTopBar> createState() => _AppTopBarState();
}

class _AppTopBarState extends ConsumerState<AppTopBar> {
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: ref.read(searchQueryProvider));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final section = ref.watch(selectedSectionProvider);
    final catalogue = ref.watch(catalogueProvider);
    final scanning = catalogue.isScanning;

    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: colors.background,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: <Widget>[
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text('DevPilot', style: theme.textTheme.labelSmall),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.chevron_right_rounded, size: 12, color: colors.textMuted),
                  ),
                  Text(
                    section.label,
                    style: theme.textTheme.labelSmall?.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(section.label, style: theme.textTheme.titleLarge),
            ],
          ),
          const SizedBox(width: 28),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Shortcuts(
                  shortcuts: <ShortcutActivator, Intent>{
                    const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                        const _FocusSearchIntent(),
                  },
                  child: Actions(
                    actions: <Type, Action<Intent>>{
                      _FocusSearchIntent: CallbackAction<_FocusSearchIntent>(
                        onInvoke: (_) {
                          _focusNode.requestFocus();
                          return null;
                        },
                      ),
                    },
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      onChanged: (value) {
                        ref.read(searchQueryProvider.notifier).state = value;
                      },
                      onSubmitted: (value) {
                        if (value.trim().isEmpty) return;
                        ref.read(selectedSectionProvider.notifier).state = AppSection.languages;
                        widget.onSearchSubmitted?.call(value);
                      },
                      style: theme.textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Search languages, SDKs, tools…  (Ctrl+F)',
                        prefixIcon: Icon(Icons.search_rounded, size: 18, color: colors.textMuted),
                        suffixIcon: _controller.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded, size: 16),
                                onPressed: () {
                                  _controller.clear();
                                  ref.read(searchQueryProvider.notifier).state = '';
                                },
                              ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          if (scanning)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      value: catalogue.scanProgress == 0 ? null : catalogue.scanProgress,
                      color: colors.brand,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    catalogue.scanningToolId == null
                        ? 'Scanning…'
                        : 'Scanning ${catalogue.scanningToolId}',
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ),
          StatusBadge(
            label: '${catalogue.snapshot.detectedCount} detected',
            tone: BadgeTone.brand,
            icon: Icons.radar_rounded,
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: 'Run a full detection scan',
            child: IconButton(
              onPressed: scanning
                  ? null
                  : () async {
                      await ref.read(catalogueProvider.notifier).scanAll();
                    },
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
          IconButton(
            tooltip: 'Activity log',
            onPressed: () {
              ref.read(selectedSectionProvider.notifier).state = AppSection.activityLogs;
            },
            icon: const Icon(Icons.receipt_long_outlined),
          ),
        ],
      ),
    );
  }
}

class _FocusSearchIntent extends Intent {
  const _FocusSearchIntent();
}
