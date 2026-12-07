/// DevPilot entry point.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devpilot/app/app.dart';
import 'package:devpilot/app/dependency_container.dart';
import 'package:devpilot/app/providers.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Bootstrapper());
}

/// Shows a branded splash while the composition root initialises.
class _Bootstrapper extends StatefulWidget {
  const _Bootstrapper();

  @override
  State<_Bootstrapper> createState() => _BootstrapperState();
}

class _BootstrapperState extends State<_Bootstrapper> {
  late Future<DependencyContainer> _containerFuture;

  @override
  void initState() {
    super.initState();
    _containerFuture = DependencyContainer.bootstrap();
  }

  void _retry() {
    setState(() {
      _containerFuture = DependencyContainer.bootstrap();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DevPilot',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: FutureBuilder<DependencyContainer>(
        future: _containerFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _BootError(error: snapshot.error!, onRetry: _retry);
          }
          if (!snapshot.hasData) {
            return const _BootSplash();
          }
          final container = snapshot.data!;
          return ProviderScope(
            overrides: <Override>[
              containerProvider.overrideWithValue(container),
            ],
            child: const DevPilotApp(),
          );
        },
      ),
    );
  }
}

class _BootSplash extends StatelessWidget {
  const _BootSplash();

  @override
  Widget build(BuildContext context) {
    const colors = AppColors.dark;
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[colors.brandGradientStart, colors.brandGradientEnd],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Center(
                child: Icon(Icons.chevron_right_rounded, color: Colors.white, size: 40),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'DevPilot',
              style: TextStyle(
                fontFamily: AppTheme.sansFamily,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Initialising the development environment…',
              style: TextStyle(
                fontFamily: AppTheme.sansFamily,
                fontSize: 13,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 24),
            const SizedBox(
              width: 180,
              child: LinearProgressIndicator(
                minHeight: 3,
                backgroundColor: colors.surfaceOverlay,
                color: colors.brand,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BootError extends StatelessWidget {
  const _BootError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    const colors = AppColors.dark;
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Row(
                  children: <Widget>[
                    Icon(Icons.error_outline_rounded, color: colors.danger),
                    SizedBox(width: 10),
                    Text(
                      'DevPilot could not start',
                      style: TextStyle(
                        fontFamily: AppTheme.sansFamily,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SelectableText(
                  '$error',
                  style: const TextStyle(
                    fontFamily: AppTheme.monoFamily,
                    fontSize: 12,
                    height: 1.5,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Try again'),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: () => exit(1),
                      child: const Text('Quit'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
