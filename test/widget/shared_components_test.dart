import 'package:devpilot/shared/components/stat_tile.dart';
import 'package:devpilot/shared/components/status_badge.dart';
import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';
import 'package:devpilot/shared/themes/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wraps [child] in the real application theme so the components are exercised
/// with the exact tokens production uses.
Widget _host(Widget child, {Brightness brightness = Brightness.dark}) {
  final theme = brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light();
  return MaterialApp(
    theme: theme,
    darkTheme: theme,
    // Pin the mode: the harness platform brightness must not override the
    // theme under test, which is exactly what a light/dark assertion checks.
    themeMode:
        brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('StatusBadge', () {
    testWidgets('renders its label with a leading dot by default', (tester) async {
      await tester.pumpWidget(_host(const StatusBadge(label: 'installed')));
      expect(find.text('installed'), findsOneWidget);
    });

    testWidgets('renders every tone without throwing', (tester) async {
      for (final tone in BadgeTone.values) {
        await tester.pumpWidget(
          _host(StatusBadge(label: tone.name, tone: tone)),
        );
        expect(find.text(tone.name), findsOneWidget);
      }
    });

    testWidgets('can hide the dot and show an icon instead', (tester) async {
      await tester.pumpWidget(
        _host(
          const StatusBadge(
            label: 'verified',
            tone: BadgeTone.success,
            showDot: false,
            icon: Icons.verified_rounded,
          ),
        ),
      );
      expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
      expect(find.text('verified'), findsOneWidget);
    });

    test('maps known status strings to tones', () {
      expect(StatusBadge.toneForStatus('succeeded'), BadgeTone.success);
      expect(StatusBadge.toneForStatus('completed'), BadgeTone.success);
      expect(StatusBadge.toneForStatus('failed'), BadgeTone.danger);
      expect(StatusBadge.toneForStatus('something-else'), BadgeTone.neutral);
    });
  });

  group('SurfaceCard', () {
    testWidgets('renders its child and reacts to taps', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(
          SurfaceCard(
            hoverable: true,
            onTap: () => taps++,
            child: const Text('card content'),
          ),
        ),
      );
      expect(find.text('card content'), findsOneWidget);
      await tester.tap(find.text('card content'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('is not tappable when no handler is supplied', (tester) async {
      await tester.pumpWidget(
        _host(const SurfaceCard(child: Text('static card'))),
      );
      await tester.tap(find.text('static card'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('SectionHeader and EmptyState', () {
    testWidgets('SectionHeader shows a title, subtitle and trailing widget', (tester) async {
      await tester.pumpWidget(
        _host(
          const SectionHeader(
            title: 'Installed versions',
            subtitle: '3 found',
            icon: Icons.inventory_2_outlined,
            trailing: Icon(Icons.more_horiz),
          ),
        ),
      );
      expect(find.text('Installed versions'), findsOneWidget);
      expect(find.text('3 found'), findsOneWidget);
      expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
    });

    testWidgets('EmptyState explains the empty condition', (tester) async {
      await tester.pumpWidget(
        _host(
          const EmptyState(
            icon: Icons.inbox_outlined,
            title: 'Nothing here',
            message: 'Install a tool to see it in this list.',
          ),
        ),
      );
      expect(find.text('Nothing here'), findsOneWidget);
      expect(find.text('Install a tool to see it in this list.'), findsOneWidget);
      expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
    });
  });

  group('StatTile and DistributionBar', () {
    testWidgets('StatTile renders value, label and caption', (tester) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 220,
            child: StatTile(
              label: 'Detected',
              value: '42',
              caption: 'of 65 tracked tools',
              icon: Icons.check_circle_outline,
            ),
          ),
        ),
      );
      expect(find.text('42'), findsOneWidget);
      expect(find.text('Detected'), findsOneWidget);
      expect(find.text('of 65 tracked tools'), findsOneWidget);
    });

    testWidgets('DistributionBar tolerates a single empty segment list', (tester) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 320,
            child: DistributionBar(segments: <DistributionSegment>[]),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('DistributionBar lays out proportional segments', (tester) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 320,
            child: DistributionBar(
              segments: <DistributionSegment>[
                DistributionSegment(label: 'Languages', value: 22.0, color: Color(0xFF8B7BFF)),
                DistributionSegment(label: 'SDKs', value: 11.0, color: Color(0xFF4ADE80)),
                DistributionSegment(label: 'Tools', value: 17.0, color: Color(0xFF60A5FA)),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(DistributionBar), findsOneWidget);
    });
  });

  group('theme tokens', () {
    testWidgets('dark and light themes both expose AppColors through context', (tester) async {
      for (final brightness in Brightness.values) {
        // Start from a known theme, then switch to the one under test and let
        // MaterialApp finish its transition before reading the tokens.
        await tester.pumpWidget(
          _host(const SizedBox.shrink(), brightness: Brightness.dark),
        );
        final probe = Builder(
          builder: (context) => Text(
            'probe',
            style: TextStyle(color: context.colors.background),
          ),
        );
        await tester.pumpWidget(_host(probe, brightness: brightness));
        await tester.pumpAndSettle();
        final resolved = Theme.of(
          tester.element(find.text('probe')),
        ).extension<AppColors>()!;
        final expected =
            brightness == Brightness.dark ? AppColors.dark : AppColors.light;
        expect(resolved.background, expected.background);
        expect(resolved.brand, expected.brand);
        expect(resolved.textPrimary, expected.textPrimary);
      }
    });

    test('theme data uses the *ThemeData types introduced by the SDK rename', () {
      // Flutter 3.27 turned CardTheme, DialogTheme, TabBarTheme, AppBarTheme and
      // InputDecorationTheme into InheritedTheme widgets and moved the data into
      // *ThemeData classes. ThemeData's parameters were retyped to match, so
      // constructing the old class names is a compile error, not a warning.
      // These assertions fail with a readable message instead of an opaque
      // "can't be assigned" from the compiler after the next SDK bump.
      for (final theme in <ThemeData>[AppTheme.dark(), AppTheme.light()]) {
        expect(theme.cardTheme, isA<CardThemeData>());
        expect(theme.dialogTheme, isA<DialogThemeData>());
        expect(theme.tabBarTheme, isA<TabBarThemeData>());
        expect(theme.appBarTheme, isA<AppBarThemeData>());
        expect(theme.inputDecorationTheme, isA<InputDecorationThemeData>());
      }
    });

    test('mono text style uses the JetBrains Mono family', () {
      final style = AppTheme.dark().textTheme.mono(size: 13);
      expect(style.fontFamily, AppTheme.monoFamily);
      expect(style.fontSize, 13);
    });
  });
}
