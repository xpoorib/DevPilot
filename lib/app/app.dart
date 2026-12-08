/// The root widget of DevPilot.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/providers.dart';
import 'package:devpilot/app/shell/app_shell.dart';

/// App widget with theming and global keyboard shortcuts.
class DevPilotApp extends ConsumerWidget {
  const DevPilotApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final settings = ref.watch(uiSettingsProvider);
    return MaterialApp(
      title: 'DevPilot',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: settings.themeMode,
      scrollBehavior: const _DesktopScrollBehavior(),
      home: const AppShell(),
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        // Windows text scaling can be extreme; clamp for consistent layout.
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: mediaQuery.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.3),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

/// Enables mouse dragging and hover scrolling like other desktop tools.
class _DesktopScrollBehavior extends MaterialScrollBehavior {
  const _DesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
        PointerDeviceKind.mouse,
        PointerDeviceKind.touch,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}
