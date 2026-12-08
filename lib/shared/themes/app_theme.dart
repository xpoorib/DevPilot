/// Theme construction for DevPilot.
///
/// Typography uses the bundled Inter variable font with a fallback chain that
/// covers Windows system fonts, and a dedicated monospace family (JetBrains
/// Mono) for paths, versions and logs.
library;

import 'package:flutter/material.dart';

import 'package:devpilot/shared/themes/app_colors.dart';

/// Density modes exposed in Settings.
enum UiDensity {
  compact('compact', 'Compact', 2.0),
  comfortable('comfortable', 'Comfortable', 0.0),
  spacious('spacious', 'Spacious', -2.0);

  const UiDensity(this.id, this.label, this.rowHeightDelta);

  final String id;
  final String label;

  /// Applied to row heights and paddings.
  final double rowHeightDelta;

  static UiDensity fromId(String? id) {
    for (final value in UiDensity.values) {
      if (value.id == id) return value;
    }
    return UiDensity.comfortable;
  }
}

/// Builds the light and dark [ThemeData] instances.
class AppTheme {
  AppTheme._();

  /// Font family for UI text.
  static const String sansFamily = 'Inter';

  /// Font family for code, paths and logs.
  static const String monoFamily = 'JetBrainsMono';

  /// Fallbacks cover a missing font asset without breaking layout.
  static const List<String> sansFallback = <String>[
    'Segoe UI',
    'Helvetica Neue',
    'Arial',
  ];

  static const List<String> monoFallback = <String>[
    'Cascadia Mono',
    'Consolas',
    'Menlo',
    'monospace',
  ];

  /// Dark theme (default).
  static ThemeData dark({UiDensity density = UiDensity.comfortable}) =>
      _build(Brightness.dark, AppColors.dark, density);

  /// Light theme.
  static ThemeData light({UiDensity density = UiDensity.comfortable}) =>
      _build(Brightness.light, AppColors.light, density);

  static ThemeData _build(Brightness brightness, AppColors colors, UiDensity density) {
    final isDark = brightness == Brightness.dark;
    final base = ThemeData(
      brightness: brightness,
      useMaterial3: true,
      fontFamily: sansFamily,
      fontFamilyFallback: sansFallback,
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      dividerColor: colors.border,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: density == UiDensity.compact
          ? VisualDensity.compact
          : density == UiDensity.spacious
              ? VisualDensity.comfortable
              : VisualDensity.standard,
    );

    final textTheme = _textTheme(colors, base.textTheme);

    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[colors],
      textTheme: textTheme,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: colors.brand,
        onPrimary: Colors.white,
        secondary: colors.brandGradientEnd,
        onSecondary: isDark ? Colors.black : Colors.white,
        error: colors.danger,
        onError: Colors.white,
        surface: colors.surface,
        onSurface: colors.textPrimary,
        surfaceContainerHighest: colors.surfaceOverlay,
        onSurfaceVariant: colors.textSecondary,
        outline: colors.border,
        outlineVariant: colors.borderStrong,
        scrim: Colors.black54,
        shadow: colors.shadow,
        inverseSurface: colors.textPrimary,
        onInverseSurface: colors.background,
        tertiary: colors.info,
      ),
      dividerTheme: DividerThemeData(color: colors.border, thickness: 1, space: 1),
      cardTheme: CardThemeData(
        color: colors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.border),
        ),
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(color: colors.textSecondary, size: 20),
      ),
      iconTheme: IconThemeData(color: colors.textSecondary, size: 20),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colors.surfaceOverlay,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        hintStyle: textTheme.bodyMedium?.copyWith(color: colors.textMuted),
        labelStyle: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.brand, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colors.danger, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.brand,
          foregroundColor: Colors.white,
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.textPrimary,
          textStyle: textTheme.labelLarge,
          side: BorderSide(color: colors.borderStrong),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.brand,
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.textSecondary,
          highlightColor: colors.surfaceOverlay,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceOverlay,
        labelStyle: textTheme.labelMedium?.copyWith(color: colors.textSecondary),
        side: BorderSide(color: colors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.border),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.surfaceOverlay,
        contentTextStyle: textTheme.bodyMedium,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: colors.borderStrong),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.surfaceOverlay,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.borderStrong),
        ),
        textStyle: textTheme.bodySmall?.copyWith(color: colors.textPrimary),
        waitDuration: const Duration(milliseconds: 500),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.brand,
        linearTrackColor: colors.surfaceOverlay,
        circularTrackColor: colors.surfaceOverlay,
        linearMinHeight: 6,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.textSecondary,
        textColor: colors.textPrimary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll<double>(8),
        radius: const Radius.circular(4),
        thumbColor: WidgetStatePropertyAll<Color>(colors.borderStrong),
        trackColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surfaceRaised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.border),
        ),
        textStyle: textTheme.bodyMedium,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return colors.textMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.brand;
          return colors.surfaceOverlay;
        }),
        trackOutlineColor: WidgetStatePropertyAll<Color>(colors.borderStrong),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.brand;
          return Colors.transparent;
        }),
        side: BorderSide(color: colors.borderStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: colors.textPrimary,
        unselectedLabelColor: colors.textMuted,
        indicatorColor: colors.brand,
        dividerColor: colors.border,
        labelStyle: textTheme.labelLarge,
        unselectedLabelStyle: textTheme.labelLarge,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: colors.textSecondary,
        collapsedIconColor: colors.textMuted,
        textColor: colors.textPrimary,
        collapsedTextColor: colors.textPrimary,
        childrenPadding: const EdgeInsets.only(left: 8, right: 8, bottom: 8),
      ),
    );
  }

  static TextTheme _textTheme(AppColors colors, TextTheme base) {
    TextStyle style(
      double size,
      FontWeight weight, {
      double? height,
      double? letterSpacing,
      Color? color,
    }) =>
        TextStyle(
          fontFamily: sansFamily,
          fontFamilyFallback: sansFallback,
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: letterSpacing,
          color: color ?? colors.textPrimary,
        );

    return base.copyWith(
      displaySmall: style(36, FontWeight.w700, height: 1.15, letterSpacing: -0.8),
      headlineMedium: style(28, FontWeight.w700, height: 1.2, letterSpacing: -0.6),
      headlineSmall: style(23, FontWeight.w600, height: 1.25, letterSpacing: -0.4),
      titleLarge: style(19, FontWeight.w600, height: 1.3, letterSpacing: -0.2),
      titleMedium: style(15.5, FontWeight.w600, height: 1.35, letterSpacing: -0.1),
      titleSmall: style(13.5, FontWeight.w600, height: 1.35),
      bodyLarge: style(15, FontWeight.w400, height: 1.5, color: colors.textPrimary),
      bodyMedium: style(13.5, FontWeight.w400, height: 1.5, color: colors.textSecondary),
      bodySmall: style(12, FontWeight.w400, height: 1.45, color: colors.textMuted),
      labelLarge: style(13.5, FontWeight.w600, height: 1.2, letterSpacing: 0.1),
      labelMedium: style(12, FontWeight.w500, height: 1.2, letterSpacing: 0.1, color: colors.textSecondary),
      labelSmall: style(11, FontWeight.w500, height: 1.2, letterSpacing: 0.2, color: colors.textMuted),
    );
  }
}

/// Monospace text style helper.
extension MonoText on TextTheme {
  TextStyle mono({double size = 12.5, FontWeight weight = FontWeight.w400, Color? color}) =>
      TextStyle(
        fontFamily: AppTheme.monoFamily,
        fontFamilyFallback: AppTheme.monoFallback,
        fontSize: size,
        fontWeight: weight,
        height: 1.5,
        color: color,
        letterSpacing: 0,
      );
}
