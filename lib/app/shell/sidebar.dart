/// The application sidebar.
///
/// Mirrors a professional developer tool: fixed 248px rail, grouped
/// destinations, live badges for running jobs and diagnostics, and a compact
/// footer with the environment state.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/navigation.dart';
import 'package:devpilot/app/providers.dart';
import 'package:devpilot/core/models/tool_category.dart';
import 'package:devpilot/shared/themes/app_colors.dart';

/// Sidebar with section navigation.
class AppSidebar extends ConsumerWidget {
  const AppSidebar({super.key, this.onNavigate});

  final void Function(AppSection section)? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final selected = ref.watch(selectedSectionProvider);
    final downloads = ref.watch(downloadJobsProvider);
    final activeDownloads = downloads.maybeWhen(
      data: (jobs) => jobs.where((j) => !j.status.isTerminal).length,
      orElse: () => 0,
    );
    final catalogue = ref.watch(catalogueProvider);
    final diagnostics = ref.watch(diagnosticsProvider);
    final issueCount = diagnostics.maybeWhen(
      data: (report) => report.errorCount,
      orElse: () => 0,
    );

    Widget badgeFor(AppSection section) {
      if (section == AppSection.downloads && activeDownloads > 0) {
        return _CountBadge(count: activeDownloads, tone: BadgeToneLocal.brand);
      }
      if (section == AppSection.diagnostics && issueCount > 0) {
        return _CountBadge(count: issueCount, tone: BadgeToneLocal.danger);
      }
      if (section == AppSection.languages ||
          section == AppSection.frameworks ||
          section == AppSection.sdksRuntimes ||
          section == AppSection.developerTools) {
        final count = catalogue.snapshot.overviews
            .where((o) => o.isDetected && _sectionForCategory(o.category.id) == section)
            .length;
        if (count > 0) {
          return _CountBadge(count: count, tone: BadgeToneLocal.neutral);
        }
      }
      return const SizedBox.shrink();
    }

    Widget item(AppSection section) => _SidebarItem(
          section: section,
          selected: selected == section,
          badge: badgeFor(section),
          onTap: () {
            ref.read(selectedSectionProvider.notifier).state = section;
            onNavigate?.call(section);
          },
        );

    return Container(
      width: 250,
      decoration: BoxDecoration(
        color: colors.sidebar,
        border: Border(right: BorderSide(color: colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            child: Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[colors.brandGradientStart, colors.brandGradientEnd],
                    ),
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: colors.brand.withAlpha(70),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(Icons.chevron_right_rounded, color: Colors.white, size: 22),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'DevPilot',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      'DEVELOPMENT ENVIRONMENT',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 8.5,
                        letterSpacing: 1.1,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              children: <Widget>[
                for (final section in AppSection.primary) item(section),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Text(
                    'OPERATIONS',
                    style: theme.textTheme.labelSmall?.copyWith(
                      letterSpacing: 1.2,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (final section in AppSection.secondary) item(section),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              children: <Widget>[
                for (final section in AppSection.footer) item(section),
                const SizedBox(height: 6),
                const _EnvironmentFooter(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static AppSection _sectionForCategory(String categoryId) =>
      AppSection.forCategory(
        ToolCategory.tryParse(categoryId) ?? ToolCategory.developerTool,
      );
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.section,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final AppSection section;
  final bool selected;
  final Widget badge;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final selected = widget.selected;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: selected
                  ? colors.sidebarSelected
                  : _hovered
                      ? colors.surfaceOverlay
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: selected ? colors.brand.withAlpha(90) : Colors.transparent,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  selected ? widget.section.selectedIcon : widget.section.icon,
                  size: 17,
                  color: selected ? colors.brand : colors.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.section.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? colors.textPrimary : colors.textSecondary,
                    ),
                  ),
                ),
                widget.badge,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small count pill used by the sidebar.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, required this.tone});

  final int count;
  final BadgeToneLocal tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (Color bg, Color fg) = switch (tone) {
      BadgeToneLocal.brand => (colors.brand, Colors.white),
      BadgeToneLocal.danger => (colors.dangerSurface, colors.danger),
      BadgeToneLocal.neutral => (colors.surfaceOverlay, colors.textMuted),
    };
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: fg,
          fontFamily: 'Inter',
        ),
      ),
    );
  }
}

enum BadgeToneLocal { brand, danger, neutral }

class _EnvironmentFooter extends ConsumerWidget {
  const _EnvironmentFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final container = ref.watch(containerProvider);
    final catalogue = ref.watch(catalogueProvider);
    final lastScan = catalogue.snapshot.lastScan;
    return Tooltip(
      message: container.isWindows
          ? 'System detection is active'
          : 'Development build: system changes are disabled',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: colors.surfaceOverlay,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: container.isWindows ? colors.success : colors.warning,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    container.isWindows ? 'Windows host' : 'Read-only host',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 11,
                      color: colors.textSecondary,
                    ),
                  ),
                  Text(
                    lastScan == null ? 'Not scanned yet' : 'Scanned ${_ago(lastScan)}',
                    style: theme.textTheme.labelSmall?.copyWith(fontSize: 9.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _ago(DateTime time) {
    final delta = DateTime.now().difference(time);
    if (delta.inMinutes < 1) return 'just now';
    if (delta.inMinutes < 60) return '${delta.inMinutes} min ago';
    if (delta.inHours < 24) return '${delta.inHours} h ago';
    return '${delta.inDays} d ago';
  }
}
