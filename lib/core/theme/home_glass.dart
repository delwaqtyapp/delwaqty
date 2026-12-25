import 'package:flutter/material.dart';

/// Glass tokens for the customer home (glass-bg-v2).
///
/// Every value is measured from the approved mockups in
/// `workspace/delwaqty-design-team/glass-bg-v2` (Founder-approved
/// 2026-12-10 20:05 EET): real glass over landmark photos, one blur (18px),
/// no opaque white, no black buttons. The tints are written as literal
/// RGBA from the mockup so a reader can check them against the render
/// without chasing another file.
///
/// All raw style values for the home glass live here (`lib/core/theme` is
/// excluded from the design-guard ratchet). Feature files only reference
/// these tokens, so they add no raw style values.
abstract final class HomeGlass {
  /// The one blur (Founder decision 2026-12-09), in logical pixels.
  static const double blur = 18.0;

  /// Day background: the pyramids. Night background: Cairo Tower.
  /// 1x, q50 JPEGs, 15-19 KB each (the approved optimized bytes).
  static const String dayBackgroundAsset =
      'assets/egypt/bg-home-day-pyramids.jpg';
  static const String nightBackgroundAsset =
      'assets/egypt/bg-home-night-cairo-tower.jpg';

  static String backgroundAsset(Brightness brightness) =>
      brightness == Brightness.dark ? nightBackgroundAsset : dayBackgroundAsset;

  /// Approved full-bleed hero (Founder approval
  /// 2026-12-11 14:47 EET): one seamless feathered scene -- Cairo
  /// Tower and felucca left, pyramids right -- in a light and a dark
  /// variant. 780x928 RGBA WebP (2x of the 390x464 design frame),
  /// alpha feathered on every edge so it melts into the page
  /// background with no hard border. Shipped bytes: 28,708 light +
  /// 13,768 dark = 42,476 (41.5 KB total).
  static const String heroLightAsset = 'assets/egypt/hero-home-light.webp';
  static const String heroDarkAsset = 'assets/egypt/hero-home-dark.webp';

  static String heroAsset(Brightness brightness) =>
      brightness == Brightness.dark ? heroDarkAsset : heroLightAsset;

  /// Full-bleed from the very top edge at natural aspect (Founder
  /// correction 2026-12-11 15:00 EET: not a cropped strip, no band,
  /// no border), feathered into the page background on every edge.
  /// Mockup-measured contrast (390x844, AR/EN, light/dark): worst
  /// logo text 8.84, location chip text 11.97, category labels 7.46.
  static Alignment heroAlignment(Brightness brightness) => Alignment.topCenter;

  /// Dark ink used for text on glass by day (mockup: #1A1035).
  static const Color dayInk = Color(0xFF1A1035);

  /// Muted text on glass by night (mockup: #EDE9FE).
  static const Color nightSecondary = Color(0xFFEDE9FE);

  /// Deep purple used for the brand wordmark and the inactive tab
  /// by day (mockup: #3B1DB0, the app's brandPurpleDeep).
  static const Color dayBrand = Color(0xFF3B1DB0);

  // -- card glass ---------------------------------------------------------
  // Day: white .22, border white .70. Night: deep purple .38, border
  // white .30. Measured from the render pixels (contrast PASS, worst 4.73).
  // The night border stays at the approved render's .30: it is a tile's edge,
  // not a control boundary, and the 3:1 rule does not apply to it.
  static const Color _cardTintDay = Color.fromRGBO(255, 255, 255, 0.22);
  static const Color _cardTintNight = Color.fromRGBO(59, 29, 176, 0.38);
  static const Color _cardBorderDay = Color.fromRGBO(255, 255, 255, 0.70);
  static const Color _cardBorderNight = Color.fromRGBO(255, 255, 255, 0.30);

  static Color cardTint(bool dark) => dark ? _cardTintNight : _cardTintDay;
  static Color cardBorder(bool dark) =>
      dark ? _cardBorderNight : _cardBorderDay;

  /// Text on glass: dark ink by day, white by night.
  static Color onGlass(bool dark) => dark ? Colors.white : dayInk;

  /// Secondary text on glass: dark ink by day, lavender by night.
  static Color onGlassSecondary(bool dark) => dark ? nightSecondary : dayInk;

  // -- location chip / category label pill --------------------------------
  // Same treatment: day white .45, border white .70; night deep purple
  // .40, border white .35. Measured: chip 15.09 (day) / 8.53 (night).
  static const Color _chipTintDay = Color.fromRGBO(255, 255, 255, 0.45);
  static const Color _chipTintNight = Color.fromRGBO(59, 29, 176, 0.40);
  static const Color _chipBorderDay = Color.fromRGBO(255, 255, 255, 0.70);
  static const Color _chipBorderNight = Color.fromRGBO(255, 255, 255, 0.35);

  static Color chipTint(bool dark) => dark ? _chipTintNight : _chipTintDay;
  static Color chipBorder(bool dark) =>
      dark ? _chipBorderNight : _chipBorderDay;

  // Location chip edge (cleanliness 3-4): the chip had no border, so
  // its glass tint edge measured 1.0-1.19:1 against the hero behind
  // it. A dayInk edge by day / white edge by night at .55 composites
  // to >=3.7:1 (day) and >=3.8:1 (night) against the measured hero
  // backgrounds, without changing the chip's shape or place.
  static const Color _locationChipBorderDay = Color.fromRGBO(26, 16, 53, 0.55);
  static const Color _locationChipBorderNight = Color.fromRGBO(
    255,
    255,
    255,
    0.55,
  );

  static Color locationChipBorder(bool dark) =>
      dark ? _locationChipBorderNight : _locationChipBorderDay;

  /// Chip / pill text: dark ink by day, white by night.
  static Color chipText(bool dark) => dark ? Colors.white : dayInk;

  // -- discovery tabs -----------------------------------------------------
  // Active tab: purple .60 + dark ink by day; deep purple .70 + white
  // by night. Border white .65 (day) / .40 (night).
  static const Color _tabActiveTintDay = Color.fromRGBO(91, 61, 240, 0.60);
  static const Color _tabActiveTintNight = Color.fromRGBO(59, 29, 176, 0.70);
  static const Color _tabActiveBorderDay = Color.fromRGBO(255, 255, 255, 0.65);
  static const Color _tabActiveBorderNight = Color.fromRGBO(
    255,
    255,
    255,
    0.40,
  );

  static Color tabActiveTint(bool dark) =>
      dark ? _tabActiveTintNight : _tabActiveTintDay;
  static Color tabActiveBorder(bool dark) =>
      dark ? _tabActiveBorderNight : _tabActiveBorderDay;
  static Color tabActiveText(bool dark) => dark ? Colors.white : dayInk;

  // Inactive tab: white .45 + deep-purple text by day; white .14 +
  // lavender text by night. Border white .75 (day) / .30 (night).
  static const Color _tabInactiveTintDay = Color.fromRGBO(255, 255, 255, 0.45);
  static const Color _tabInactiveTintNight = Color.fromRGBO(
    255,
    255,
    255,
    0.14,
  );
  static const Color _tabInactiveBorderDay = Color.fromRGBO(
    255,
    255,
    255,
    0.75,
  );
  static const Color _tabInactiveBorderNight = Color.fromRGBO(
    255,
    255,
    255,
    0.35,
  );

  static Color tabInactiveTint(bool dark) =>
      dark ? _tabInactiveTintNight : _tabInactiveTintDay;
  static Color tabInactiveBorder(bool dark) =>
      dark ? _tabInactiveBorderNight : _tabInactiveBorderDay;
  static Color tabInactiveText(bool dark) => dark ? nightSecondary : dayBrand;

  // -- premium discovery cards / tabs (approved image 2026-12-11) ---------
  // White premium card by day, deep-purple card by night; lavender
  // delivery bar; gold rating chip; red ribbon (rendered only from real
  // featured/verified data -- never an invented discount).
  static const Color _premiumCardDay = Color.fromRGBO(255, 255, 255, 0.94);
  static const Color _premiumCardNight = Color.fromRGBO(42, 29, 82, 0.92);
  static const Color _premiumBorderDay = Color.fromRGBO(124, 58, 237, 0.14);
  static const Color _premiumBorderNight = Color.fromRGBO(255, 255, 255, 0.22);

  static Color premiumCardSurface(bool dark) =>
      dark ? _premiumCardNight : _premiumCardDay;
  static Color premiumCardBorder(bool dark) =>
      dark ? _premiumBorderNight : _premiumBorderDay;
  static Color premiumCardText(bool dark) => dark ? Colors.white : dayInk;
  static Color premiumCardMuted(bool dark) =>
      dark ? nightSecondary : const Color(0xFF5B5470);

  static const Color _deliveryBarDay = Color.fromRGBO(237, 233, 254, 0.9);
  static const Color _deliveryBarNight = Color.fromRGBO(255, 255, 255, 0.12);
  static Color deliveryBarTint(bool dark) =>
      dark ? _deliveryBarNight : _deliveryBarDay;

  static const Color ratingChipTint = Color(0xFFFFF3D6);
  static const Color ribbonStart = Color(0xFFE11D48);
  static const Color ribbonEnd = Color(0xFFBE123C);

  // Selected discovery tab: solid purple pill, white label (approved
  // image). White on the gradient stops measures 6.23:1 and 5.70:1.
  static const Color tabSelectedStart = Color(0xFF5B3DF0);
  static const Color tabSelectedEnd = Color(0xFF7C3AED);
  static const Color _tabIdleDay = Color.fromRGBO(255, 255, 255, 0.68);
  static const Color _tabIdleNight = Color.fromRGBO(255, 255, 255, 0.12);
  static Color tabIdleTint(bool dark) => dark ? _tabIdleNight : _tabIdleDay;

  // Home discovery over the hero melt (UI HOLD 7630343532): in dark mode
  // the melt behind the discovery heading and idle tabs is light
  // lavender (pill ~RGB 193,164,245 in home_body_ar_dark), so the white
  // night ink measured 1.76:1 / 1.91:1 and the heading 2.47:1. The home
  // surface therefore keeps a light lavender pill with dark ink in both
  // themes -- dayInk on this tint over the melt measures ~14:1, and the
  // near-opaque tint keeps that contrast when the section scrolls over
  // the dark night background (~13:1). Restaurants keep tabIdleTint /
  // tabInactiveText above (dark idle tabs there measure 10.10:1).
  static const Color tabIdleMeltTint = Color.fromRGBO(237, 233, 254, 0.92);
  static const Color tabIdleMeltBorder = Color.fromRGBO(124, 58, 237, 0.35);
  static const Color tabIdleMeltText = dayInk;

  /// Discovery heading ink on the home melt: dark ink in both themes,
  /// because the melt band behind it is light lavender at night too
  /// (the white premiumCardText measured 2.47:1). The flame icon takes
  /// the same ink at night (brandViolet there is 1.85:1).
  static const Color discoveryHeadingInk = dayInk;

  /// Light lavender glass band behind the discovery heading, night
  /// only (UI HOLD 7633529197): on the regenerated dark melt the ring
  /// behind the heading measured RGB(133,111,209), so the dayInk
  /// heading read 3.80:1 from the golden pixels -- and darkening the
  /// ink cannot fix it (even pure black medians ~4.6:1 there). At
  /// 0.40 this tint measured ring RGB(154,137,213) in the regenerated
  /// golden, 4.98:1 under the ink median RGB(42,29,79); 0.45 keeps a
  /// margin over the 4.5:1 bar. Light theme gets no band, so its
  /// pixels do not move.
  static const Color discoveryHeadingBand = Color.fromRGBO(237, 233, 254, 0.45);
  static const double discoveryHeadingBandRadius = 18.0;

  // -- bottom navigation glass (Founder direction 2026-12-11 17:01 EET) --
  // Translucent lavender-white by day, translucent deep purple by night,
  // blur 18 (HomeGlass.blur). Computed from the token alphas: dayInk
  // on the day tint over a white page measures 17.96:1; white on the
  // night tint over the dark scaffold (#160E2C) measures 17.03:1.
  static const Color _navTintDay = Color.fromRGBO(255, 255, 255, 0.58);
  static const Color _navTintNight = Color.fromRGBO(42, 29, 82, 0.46);
  static const Color _navBorderDay = Color.fromRGBO(255, 255, 255, 0.72);
  static const Color _navBorderNight = Color.fromRGBO(255, 255, 255, 0.35);
  static Color navTint(bool dark) => dark ? _navTintNight : _navTintDay;
  static Color navBorder(bool dark) => dark ? _navBorderNight : _navBorderDay;

  // -- founder bottom navigation (approved image 2026-12-17) --------------
  // Full-width black bar in BOTH themes: real backdrop blur so the page
  // behind reads through it blurred, filled icons on top. Values below
  // are the ChatGPT 15-point fix list measured at 390dp width, with
  // the round-2 deepening: tint rgba(0,0,0,0.90) (over white
  // composites to RGB(26,26,26), luminance 0.010 -- the reference
  // bar's measured median 23, not the 0.82 charcoal 46), backdrop
  // blur 22px on the content behind the bar (never on
  // the icons), no top hairline, bar height 69dp with the icon centre
  // 30dp from the top and the system bottom inset kept separate below
  // the 69. The fix list's 110% saturation is dropped: Flutter offers
  // no colour-matrix backdrop filter, and a BlendMode.saturation
  // overlay measured hue-dependent with luminance contamination (see
  // founder_bottom_nav.dart); at 10% transmission its visible
  // contribution is small. The widget test re-measures the bar
  // luminance, the 0.90 transmission, the backdrop blur over busy
  // content, the icon centres, the dot geometry and the icon contrast
  // from rendered pixels.
  static const double founderNavBlur = 22.0;

  /// Light-mode blur for weak devices: the backdrop blur is the bar's
  /// dominant raster cost, so the adaptive light mode (frame-time
  /// monitored, see founder_bottom_nav.dart) drops the sigma to this
  /// and removes the scroll-glow halos.
  static const double founderNavBlurLight = 8.0;

  static const Color founderNavTint = Color.fromRGBO(0, 0, 0, 0.90);

  /// Per-icon idle colours from the fix list (flat, no violet tint, no
  /// metallic gradient); the selected icon is [founderNavIconSelected].
  static const Color founderNavIconMenu = Color(0xFFC9C9C9);
  static const Color founderNavIconFace = Color(0xFFCECECE);
  static const Color founderNavIconChat = Color(0xFFD0D0D0);
  static const Color founderNavIconSearch = Color(0xFFCECECE);
  static const Color founderNavIconHome = Color(0xFFFFFFFF);
  static const Color founderNavIconSelected = Color(0xFFFFFFFF);

  /// Alert dot on the home icon: 6dp, #F04468, placed physically at
  /// left:-3 / top:-3 of the home icon box.
  static const Color founderNavDot = Color(0xFFF04468);
  static const double founderNavDotSize = 6.0;

  /// Bar height above the system bottom inset; the icon centre sits
  /// [founderNavIconCenterTop] dp below the bar's top edge. Five equal
  /// slots inside 9.5dp horizontal padding keep every touch target at
  /// least 44dp wide on a 240dp-wide screen and 69dp tall everywhere.
  static const double founderNavHeight = 69.0;
  static const double founderNavIconCenterTop = 30.0;
  static const double founderNavHorizontalPadding = 9.5;

  // -- brand wordmark -----------------------------------------------------
  // Over the light day photo the wordmark is deep purple; over the dark
  // night photo it is white (mockup). The soft shadow stays in both.
  static Color lockupText(bool dark) => dark ? Colors.white : dayBrand;
}
