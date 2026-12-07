import 'dart:ui';

import 'package:delwaqty/core/theme/app_elevation.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/glass_field.dart';
import 'package:flutter/material.dart';

class GlassCard extends StatelessWidget {
  const GlassCard({
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = AppSpacing.radiusCard,
    this.blurAmount,
    this.borderColor,
    this.backgroundColor,
    this.borderWidth = 1,
    this.boxShadow = AppElevation.shadowCard,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double? blurAmount;
  final Color? borderColor;
  final Color? backgroundColor;
  final double borderWidth;
  final List<BoxShadow> boxShadow;

  @override
  Widget build(BuildContext context) {
    // The panel takes its fill and blur from the field in force, so a screen
    // never names a glass colour and the owner's choice is one value rather
    // than a redraw. An explicit colour still wins for the panels that need to
    // stand out (the gold totals bar, for one).
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final GlassFieldData field = GlassFieldData.of(context);
    final GlassPanelFill fill = field.panelFill;
    final Color effectiveBg =
        backgroundColor ??
        (field.kind == GlassFieldKind.flatWhite
            ? colorScheme.surfaceContainerHighest.withValues(alpha: fill.alpha)
            : field.panelFillColor.withValues(alpha: fill.alpha));
    final Color effectiveBorder =
        borderColor ??
        field.panelBorder ??
        colorScheme.outline.withValues(alpha: 0.15);
    // Blur is the fill's business: the login reference has none, so a panel on
    // that fill must not pay for a BackdropFilter it does not use.
    final double effectiveBlur = blurAmount ?? field.panelBlur;

    final Widget panel = Container(
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: effectiveBorder, width: borderWidth),
      ),
      padding: padding,
      child: child,
    );

    // The shadow lives on the outer container: the inner ClipRRect would clip a
    // shadow painted inside it, so it has to sit outside the clip.
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: boxShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: effectiveBlur > 0
            ? BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: effectiveBlur,
                  sigmaY: effectiveBlur,
                ),
                child: panel,
              )
            : panel,
      ),
    );
  }
}
