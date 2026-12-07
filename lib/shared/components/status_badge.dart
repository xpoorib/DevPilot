/// Small semantic status pill.
library;

import 'package:flutter/material.dart';

import 'package:devpilot/shared/themes/app_colors.dart';

/// The semantic tone of a [StatusBadge].
enum BadgeTone { neutral, brand, success, warning, danger, info }

/// A compact status label with a leading dot or icon.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    this.tone = BadgeTone.neutral,
    this.icon,
    this.showDot = true,
    this.dense = false,
    this.tooltip,
  });

  final String label;
  final BadgeTone tone;
  final IconData? icon;
  final bool showDot;
  final bool dense;
  final String? tooltip;

  /// Maps a status string (`installed`, `failed`, ...) to a tone.
  static BadgeTone toneForStatus(String status) {
    switch (status) {
      case 'success':
      case 'installed':
      case 'completed':
      case 'succeeded':
      case 'active':
      case 'detected':
        return BadgeTone.success;
      case 'warning':
      case 'update':
      case 'partial':
      case 'outdated':
        return BadgeTone.warning;
      case 'error':
      case 'failed':
      case 'missing':
      case 'cancelled':
        return BadgeTone.danger;
      case 'info':
      case 'queued':
      case 'running':
      case 'downloading':
        return BadgeTone.info;
      case 'managed':
      case 'brand':
        return BadgeTone.brand;
      default:
        return BadgeTone.neutral;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final Color foreground;
    final Color background;
    switch (tone) {
      case BadgeTone.brand:
        foreground = colors.brand;
        background = colors.brandMuted;
      case BadgeTone.success:
        foreground = colors.success;
        background = colors.successSurface;
      case BadgeTone.warning:
        foreground = colors.warning;
        background = colors.warningSurface;
      case BadgeTone.danger:
        foreground = colors.danger;
        background = colors.dangerSurface;
      case BadgeTone.info:
        foreground = colors.info;
        background = colors.infoSurface;
      case BadgeTone.neutral:
        foreground = colors.textSecondary;
        background = colors.surfaceOverlay;
    }

    final badge = Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 6 : 8,
        vertical: dense ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: foreground.withAlpha(56)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: dense ? 11 : 12.5, color: foreground),
            const SizedBox(width: 4),
          ] else if (showDot)
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Container(
                width: dense ? 5 : 6,
                height: dense ? 5 : 6,
                decoration: BoxDecoration(color: foreground, shape: BoxShape.circle),
              ),
            ),
          Text(
            label,
            style: TextStyle(
              fontSize: dense ? 10.5 : 11.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
              color: foreground,
              fontFamily: 'Inter',
            ),
          ),
        ],
      ),
    );
    if (tooltip == null) return badge;
    return Tooltip(message: tooltip!, child: badge);
  }
}
