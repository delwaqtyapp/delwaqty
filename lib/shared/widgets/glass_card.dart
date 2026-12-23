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
            // A Material sits between the card's background and the child so a
            // ListTile (or any ink-based child) can paint its splash: without
            // it, Flutter asserts "ListTile background color or ink splashes may
            // be invisible" and the row loses its tap feedback. Transparency
            // keeps the card's own colour and blur visible underneath.
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}
