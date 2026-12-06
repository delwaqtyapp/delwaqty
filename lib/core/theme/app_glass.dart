import 'package:flutter/material.dart';

import 'app_spacing.dart';

/// Glass surface tokens for the Delwaqty platform.
///
/// Glass only reads as glass when something tinted sits behind it. Every
/// screen that uses these tokens paints `GlassCanvas` (or a photo) behind its
/// content first: over a flat white scaffold the same values render as a grey
/// box with a hairline border, which is what the app does today.
///
/// The approved reference look is the supply-wallet mockup in both modes. The
/// numbers here reproduce it: a light card over the canvas measures #FCFCFF
/// against the mockup's #FBFAFF, and a dark card #321F59 against #241A3E.
abstract final class AppGlass {
  // Blur ------------------------------------------------------------------

  /// Blur for cards, tiles and chips sitting on the canvas.
  static const double blurCard = 20;

  /// Blur for sheets, dialogs and the drawer.
  static const double blurPanel = 28;

  /// Blur for floating nav bars and overlays that must detach from content.
  static const double blurOverlay = 40;

  // Fill ------------------------------------------------------------------

  /// Standard card fill.
  static Color fill(Brightness brightness) => brightness == Brightness.light
      ? const Color(0xDBFFFFFF) // white 86%
      : const Color(0x248B5CF6); // brandViolet 14%

  /// Fill for a card placed directly over photography, so the photo reads.
  ///
  /// Light can stay thin because dark text over a bright photo is safe: white
  /// 72% over the daylight sky measures 15.3:1 against onSurface. Dark cannot:
  /// a 10% violet fill leaves the card as bright as the photo it sits on, and
  /// the dark theme's light text then measures 1.61:1 over the sky and 1.05:1
  /// over the horizon glow.
  ///
  /// The number that decides the dark fill is the brightest pixel of the
  /// photograph itself, sampled under the band a card occupies: (255, 239,
  /// 111), a lit window on the dusk hero. Composited once at 65% it measures
  /// 4.87:1 against onSurface - a pass thin enough that a palette change ends
  /// it. At 75% the same pixel measures 6.80:1, the horizon glow 6.92:1 and
  /// the sky 8.42:1. The token is therefore 75%, and the test asserts the
  /// alpha itself so thinning it fails before it ships.
  ///
  /// Sample the photograph, never a rendered card: a pixel taken from a render
  /// already contains the fill, and compositing again measures a colour no
  /// screen shows - it read 10.28:1 where the screen reads 4.87:1.
  static Color fillOverImage(Brightness brightness) =>
      brightness == Brightness.light
      ? const Color(0xB8FFFFFF) // white 72%
      : const Color(0xBF1A1228); // warm dark 75%

  /// Fill for sheets and dialogs: denser, because they carry the text.
  static Color fillPanel(Brightness brightness) =>
      brightness == Brightness.light
      ? const Color(0xF2FFFFFF) // white 95%
      : const Color(0x338B5CF6); // brandViolet 20%

  /// Fill for a tile nested inside a glass card: one step quieter.
  static Color fillNested(Brightness brightness) =>
      brightness == Brightness.light
      ? const Color(0x99FFFFFF) // white 60%
      : const Color(0x148B5CF6); // brandViolet 8%

  // Border ----------------------------------------------------------------

  /// Hairline border width. Glass never uses more than 1 logical pixel.
  static const double borderWidth = 1;

  /// Card border.
  static Color border(Brightness brightness) => brightness == Brightness.light
      ? const Color(0x99FFFFFF) // white 60%
      : const Color(0x59A78BFA); // violet 300 at 35%

  /// Inner top highlight: the light line that sells the glass edge.
  static Color highlight(Brightness brightness) =>
      brightness == Brightness.light
      ? const Color(0xE6FFFFFF) // white 90%
      : const Color(0x1FFFFFFF); // white 12%

  // Shadow ----------------------------------------------------------------

  /// Card shadow. Light mode keeps a brand-tinted ambient shadow; dark mode
  /// relies on one deeper shadow because the border does the separation.
  static List<BoxShadow> shadow(Brightness brightness) =>
      brightness == Brightness.light
      ? const [
          BoxShadow(
            color: Color(0x1A3B1DB0),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 32,
            offset: Offset(0, 12),
          ),
        ];

  // Radius ----------------------------------------------------------------

  /// Card radius, 24. Matches [AppSpacing.radiusCard].
  static const double radiusCard = AppSpacing.radiusCard;

  /// Sheet and dialog radius, 24.
  static const double radiusPanel = AppSpacing.radiusCard;

  /// Tile nested inside a card, 16.
  static const double radiusNested = AppSpacing.radiusXl;

  /// Pill and chip radius, 999.
  static const double radiusPill = AppSpacing.radiusPill;

  /// Nested radius rule: a child corner sits one step (8) inside its parent
  /// and never below [AppSpacing.radiusLg], so corners stay concentric.
  ///
  /// The floor wins over the step: a parent at 17-19 would otherwise give a
  /// child of 9-11, below the documented minimum. A parent at or under the
  /// floor keeps its own radius, because a child cannot be rounder than the
  /// surface it sits in.
  static double nestedRadius(double outer) {
    if (outer <= AppSpacing.radiusLg) return outer;
    final double stepped = outer - AppSpacing.d8;
    return stepped < AppSpacing.radiusLg ? AppSpacing.radiusLg : stepped;
  }

  // Canvas ----------------------------------------------------------------

  /// The tinted backdrop glass is designed against, top to bottom, light.
  static const List<Color> canvasLight = [
    Color(0xFFF5F3FF),
    Color(0xFFE9E3FE),
    Color(0xFFE1DAF9),
  ];

  /// The tinted backdrop glass is designed against, top to bottom, dark.
  static const List<Color> canvasDark = [
    Color(0xFF1E1233),
    Color(0xFF241640),
    Color(0xFF2A1B45),
  ];

  /// Canvas gradient stops for the current mode.
  static List<Color> canvas(Brightness brightness) =>
      brightness == Brightness.light ? canvasLight : canvasDark;

  /// Corner glow that gives the canvas depth. Painted top-start in light and
  /// top-start plus bottom-end in dark.
  static const Color canvasGlow = Color(0x338B5CF6); // violet 20%

  /// Text on glass clears 4.5:1 in both modes at every fill above; the
  /// lightest light fill (#FCFCFF) still measures about 15:1 against
  /// [ColorScheme.onSurface] and the dark card about 11:1 against white.
  static const double minTextContrast = 4.5;
}
