import 'package:flutter/material.dart';

import 'package:delwaqty/shared/widgets/cairo_hero_painter.dart';

/// Backdrop of the customer home top area: the Cairo panorama (dusk in dark
/// mode, daylight in light mode) in a fixed-height band that dissolves into
/// the page background. One image and one gradient layer: no blur, no glass,
/// and no hard edge where the band ends. [CairoHeroPainter] is the fallback
/// while the image loads or if it fails.
///
/// Place it at the top of a `Stack`; [height] is the full band height.
class HomeHeroBackdrop extends StatelessWidget {
  const HomeHeroBackdrop({super.key, required this.height});

  final double height;

  /// The gradient is clear until here, then reaches the page colour.
  static const double fadeStart = 0.54;

  /// Top-row colours of the two images (the sky behind the image).
  static const Color duskSky = Color(0xFF302B8A);
  static const Color daylightSky = Color(0xFF50C3EC);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final asset = dark
        ? 'assets/egypt/home_hero_dusk.webp'
        : 'assets/egypt/home_hero_daylight.webp';

    Widget fallback() => CustomPaint(painter: CairoHeroPainter(dark: dark));

    return SizedBox(
      height: height,
      width: double.infinity,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bg.withValues(alpha: 0), bg],
            stops: const [fadeStart, 1],
          ),
        ),
        child: ColoredBox(
          color: dark ? duskSky : daylightSky,
          child: Image.asset(
            asset,
            fit: BoxFit.cover,
            alignment: const Alignment(0, 0.6),
            width: double.infinity,
            height: height,
            cacheWidth: 1200,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            frameBuilder: (_, child, frame, sync) =>
                (frame == null && !sync) ? fallback() : child,
            errorBuilder: (_, _, _) => fallback(),
          ),
        ),
      ),
    );
  }
}
