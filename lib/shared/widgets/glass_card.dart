import 'dart:ui';

import 'package:delwaqty/core/theme/app_glass.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';

/// A glass surface.
///
/// Values come from [AppGlass]; nothing here is a hand-picked number. Glass
/// only reads as glass over the tinted canvas: put the screen inside
/// `GlassCanvas` (or over a photo) with a transparent Scaffold first, or the
/// card renders as a grey box with a hairline border.
class GlassCard extends StatelessWidget {
  const GlassCard({
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = AppGlass.radiusCard,
    this.blurAmount,
    this.borderColor,
    this.backgroundColor,
    this.borderWidth = AppGlass.borderWidth,
    this.boxShadow,
    this.overImage = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  /// Overrides [AppGlass.blurCard]. Use [AppGlass.blurPanel] for sheets.
  final double? blurAmount;
  final Color? borderColor;

  /// Overrides [AppGlass.fill]. Pass [AppGlass.fillPanel] for a sheet.
  final Color? backgroundColor;
  final double borderWidth;

  /// Overrides [AppGlass.shadow].
  final List<BoxShadow>? boxShadow;

  /// True when the card sits directly on a photo, which needs the lighter
  /// [AppGlass.fillOverImage] so the image still reads through.
  final bool overImage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;

    final effectiveBg =
        backgroundColor ??
        (overImage
            ? AppGlass.fillOverImage(brightness)
            : AppGlass.fill(brightness));
    final effectiveBorder = borderColor ?? AppGlass.border(brightness);
    final effectiveBlur = blurAmount ?? AppGlass.blurCard;
    final effectiveShadow = boxShadow ?? AppGlass.shadow(brightness);
    // The highlight is a border, so it follows the same rule: at zero there is
    // nothing to light, and painting it would trip the hairline assertion.
    final bool hasBorder = borderWidth > 0;

    // The shadow lives on the outer container: the inner ClipRRect would
    // clip a shadow painted inside it, so it has to sit outside the clip.
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: effectiveShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: effectiveBlur,
            sigmaY: effectiveBlur,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: effectiveBg,
              borderRadius: BorderRadius.circular(borderRadius),
              // A zero-width BorderSide is a hairline border, and Flutter
              // asserts on a hairline border drawn with a non-zero radius.
              // Zero means "no border", so nothing is passed at all.
              border: hasBorder
                  ? Border.all(color: effectiveBorder, width: borderWidth)
                  : null,
            ),
            // The 1px top highlight is painted in the foreground so it sits
            // above the fill and reads as the lit edge of the glass.
            foregroundDecoration: hasBorder
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(borderRadius),
                    border: Border(
                      top: BorderSide(
                        color: AppGlass.highlight(brightness),
                        width: borderWidth,
                      ),
                    ),
                  )
                : null,
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}
