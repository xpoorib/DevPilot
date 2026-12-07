/// Dashboard metric tile.
library;

import 'package:flutter/material.dart';

import 'package:devpilot/shared/components/surface_card.dart';
import 'package:devpilot/shared/themes/app_colors.dart';

/// A compact metric card with icon, value, label and optional trend line.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.caption,
    this.accent,
    this.footnote,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? caption;
  final Color? accent;
  final Widget? footnote;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final accentColor = accent ?? colors.brand;
    return SurfaceCard(
      hoverable: true,
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: accentColor.withAlpha(26),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: accentColor.withAlpha(60)),
                ),
                child: Icon(icon, size: 16, color: accentColor),
              ),
              const Spacer(),
              if (caption != null)
                Flexible(
                  child: Text(
                    caption!,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: theme.textTheme.bodySmall),
          if (footnote != null) ...<Widget>[
            const SizedBox(height: 10),
            footnote!,
          ],
        ],
      ),
    );
  }
}

/// A segmented horizontal bar used for category distribution.
class DistributionBar extends StatelessWidget {
  const DistributionBar({
    super.key,
    required this.segments,
    this.height = 8,
  });

  final List<DistributionSegment> segments;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final total = segments.fold<double>(0, (sum, s) => sum + s.value);
    if (total <= 0) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: colors.surfaceOverlay,
          borderRadius: BorderRadius.circular(height),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Row(
          children: <Widget>[
            for (final segment in segments)
              if (segment.value > 0)
                Expanded(
                  flex: (segment.value / total * 1000).round().clamp(1, 1000000),
                  child: Tooltip(
                    message: '${segment.label}: ${segment.value.round()}',
                    child: Container(color: segment.color),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// One segment of a [DistributionBar].
class DistributionSegment {
  const DistributionSegment({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final double value;
  final Color color;
}
