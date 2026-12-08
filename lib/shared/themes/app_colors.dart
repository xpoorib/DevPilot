/// Colour tokens for DevPilot's dark and light themes.
///
/// The palette is built around a violet/indigo brand accent, a cool near-black
/// surface stack for dark mode and a paper-white stack for light mode. Semantic
/// colours are defined once so screens never hardcode hex values.
library;

import 'package:flutter/material.dart';

/// Semantic colour set used by both themes.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.brand,
    required this.brandMuted,
    required this.brandGradientStart,
    required this.brandGradientEnd,
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceOverlay,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.success,
    required this.successSurface,
    required this.warning,
    required this.warningSurface,
    required this.danger,
    required this.dangerSurface,
    required this.info,
    required this.infoSurface,
    required this.codeBackground,
    required this.sidebar,
    required this.sidebarSelected,
    required this.shadow,
    required this.skeleton,
  });

  final Color brand;
  final Color brandMuted;
  final Color brandGradientStart;
  final Color brandGradientEnd;
  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color surfaceOverlay;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color success;
  final Color successSurface;
  final Color warning;
  final Color warningSurface;
  final Color danger;
  final Color dangerSurface;
  final Color info;
  final Color infoSurface;
  final Color codeBackground;
  final Color sidebar;
  final Color sidebarSelected;
  final Color shadow;
  final Color skeleton;

  /// Dark theme palette.
  static const AppColors dark = AppColors(
    brand: Color(0xFF8B7BFF),
    brandMuted: Color(0xFF2A2A46),
    brandGradientStart: Color(0xFF7C5CFF),
    brandGradientEnd: Color(0xFF22D3EE),
    background: Color(0xFF0B0C10),
    surface: Color(0xFF121319),
    surfaceRaised: Color(0xFF171922),
    surfaceOverlay: Color(0xFF1D1F2A),
    border: Color(0xFF23252F),
    borderStrong: Color(0xFF32343F),
    textPrimary: Color(0xFFF2F3F7),
    textSecondary: Color(0xFFA6A9B8),
    textMuted: Color(0xFF6E7284),
    success: Color(0xFF3DD68C),
    successSurface: Color(0xFF10251C),
    warning: Color(0xFFF5B454),
    warningSurface: Color(0xFF2A2113),
    danger: Color(0xFFFF6B6B),
    dangerSurface: Color(0xFF2B1517),
    info: Color(0xFF5AC8FA),
    infoSurface: Color(0xFF102230),
    codeBackground: Color(0xFF0E0F14),
    sidebar: Color(0xFF0E0F14),
    sidebarSelected: Color(0xFF1D1B33),
    shadow: Color(0x66000000),
    skeleton: Color(0xFF1B1D26),
  );

  /// Light theme palette.
  static const AppColors light = AppColors(
    brand: Color(0xFF5B45E0),
    brandMuted: Color(0xFFEDE9FE),
    brandGradientStart: Color(0xFF6D4AFF),
    brandGradientEnd: Color(0xFF0EA5C6),
    background: Color(0xFFF6F7FB),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceOverlay: Color(0xFFF1F2F7),
    border: Color(0xFFE4E6EF),
    borderStrong: Color(0xFFD2D5E2),
    textPrimary: Color(0xFF14151C),
    textSecondary: Color(0xFF4C4F60),
    textMuted: Color(0xFF868A9C),
    success: Color(0xFF15803D),
    successSurface: Color(0xFFE7F7EE),
    warning: Color(0xFFB45309),
    warningSurface: Color(0xFFFEF4E2),
    danger: Color(0xFFDC2626),
    dangerSurface: Color(0xFFFDECEC),
    info: Color(0xFF0369A1),
    infoSurface: Color(0xFFE6F4FC),
    codeBackground: Color(0xFFF2F3F8),
    sidebar: Color(0xFFFBFCFF),
    sidebarSelected: Color(0xFFEFEBFF),
    shadow: Color(0x14000000),
    skeleton: Color(0xFFEDEEF4),
  );

  /// Colour for a semantic status name.
  Color forStatus(String status) {
    switch (status) {
      case 'success':
      case 'installed':
      case 'completed':
      case 'succeeded':
        return success;
      case 'warning':
      case 'update':
      case 'partial':
        return warning;
      case 'error':
      case 'failed':
      case 'missing':
        return danger;
      case 'info':
      case 'detected':
        return info;
      default:
        return textSecondary;
    }
  }

  /// Surface colour matching a status.
  Color surfaceForStatus(String status) {
    switch (status) {
      case 'success':
      case 'installed':
      case 'completed':
      case 'succeeded':
        return successSurface;
      case 'warning':
      case 'update':
        return warningSurface;
      case 'error':
      case 'failed':
        return dangerSurface;
      case 'info':
        return infoSurface;
      default:
        return surfaceOverlay;
    }
  }

  @override
  AppColors copyWith({
    Color? brand,
    Color? brandMuted,
    Color? brandGradientStart,
    Color? brandGradientEnd,
    Color? background,
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceOverlay,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? success,
    Color? successSurface,
    Color? warning,
    Color? warningSurface,
    Color? danger,
    Color? dangerSurface,
    Color? info,
    Color? infoSurface,
    Color? codeBackground,
    Color? sidebar,
    Color? sidebarSelected,
    Color? shadow,
    Color? skeleton,
  }) {
    return AppColors(
      brand: brand ?? this.brand,
      brandMuted: brandMuted ?? this.brandMuted,
      brandGradientStart: brandGradientStart ?? this.brandGradientStart,
      brandGradientEnd: brandGradientEnd ?? this.brandGradientEnd,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceOverlay: surfaceOverlay ?? this.surfaceOverlay,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      success: success ?? this.success,
      successSurface: successSurface ?? this.successSurface,
      warning: warning ?? this.warning,
      warningSurface: warningSurface ?? this.warningSurface,
      danger: danger ?? this.danger,
      dangerSurface: dangerSurface ?? this.dangerSurface,
      info: info ?? this.info,
      infoSurface: infoSurface ?? this.infoSurface,
      codeBackground: codeBackground ?? this.codeBackground,
      sidebar: sidebar ?? this.sidebar,
      sidebarSelected: sidebarSelected ?? this.sidebarSelected,
      shadow: shadow ?? this.shadow,
      skeleton: skeleton ?? this.skeleton,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return AppColors(
      brand: mix(brand, other.brand),
      brandMuted: mix(brandMuted, other.brandMuted),
      brandGradientStart: mix(brandGradientStart, other.brandGradientStart),
      brandGradientEnd: mix(brandGradientEnd, other.brandGradientEnd),
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      surfaceRaised: mix(surfaceRaised, other.surfaceRaised),
      surfaceOverlay: mix(surfaceOverlay, other.surfaceOverlay),
      border: mix(border, other.border),
      borderStrong: mix(borderStrong, other.borderStrong),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      textMuted: mix(textMuted, other.textMuted),
      success: mix(success, other.success),
      successSurface: mix(successSurface, other.successSurface),
      warning: mix(warning, other.warning),
      warningSurface: mix(warningSurface, other.warningSurface),
      danger: mix(danger, other.danger),
      dangerSurface: mix(dangerSurface, other.dangerSurface),
      info: mix(info, other.info),
      infoSurface: mix(infoSurface, other.infoSurface),
      codeBackground: mix(codeBackground, other.codeBackground),
      sidebar: mix(sidebar, other.sidebar),
      sidebarSelected: mix(sidebarSelected, other.sidebarSelected),
      shadow: mix(shadow, other.shadow),
      skeleton: mix(skeleton, other.skeleton),
    );
  }
}

/// Convenience accessor: `context.colors.brand`.
extension AppColorsX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>() ?? AppColors.dark;
}
