import 'dart:ui';

import 'package:delwaqty/core/theme/app_elevation.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';

class GlassCard extends StatelessWidget {
  const GlassCard({
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = AppSpacing.radiusCard,
    this.blurAmount = 16,
    this.borderColor,
    this.backgroundColor,
    this.borderWidth = 1,
    this.boxShadow = AppElevation.shadowNone,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double blurAmount;
  final Color? borderColor;
  final Color? backgroundColor;
  final double borderWidth;
  final List<BoxShadow> boxShadow;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final effectiveBg =
        backgroundColor ??
        colorScheme.surfaceContainerHighest.withValues(alpha: 0.4);
    final effectiveBorder =
        borderColor ?? colorScheme.outline.withValues(alpha: 0.15);

    // The shadow lives on the outer container: the inner ClipRRect would
    // clip a shadow painted inside it, so it has to sit outside the clip.
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: boxShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurAmount, sigmaY: blurAmount),
          child: Container(
            decoration: BoxDecoration(
              color: effectiveBg,
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(color: effectiveBorder, width: borderWidth),
            ),
            padding: padding,
            // Ink paints on the nearest Material ancestor, and that ancestor
            // was the Scaffold's - which sits behind this decoration, so every
            // ListTile splash was painted underneath the glass and never seen.
            // A transparent Material here is inside the ClipRRect (so the
            // splash keeps the card's radius) and paints above the decoration.
            child: Material(
              type: MaterialType.transparency,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
