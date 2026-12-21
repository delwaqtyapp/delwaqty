import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression guard for the approved glass-bg-v2 tokens: the literal
/// RGBA values are measured from the approved mockups (Founder-approved
/// 2026-12-10 20:05 EET). If a value here changes, the home no longer
/// matches the approved design.
void main() {
  test('home glass tokens match the approved glass-bg-v2 mockup', () {
    expect(HomeGlass.blur, 18.0);
    expect(
      HomeGlass.dayBackgroundAsset,
      'assets/egypt/bg-home-day-pyramids.jpg',
    );
    expect(
      HomeGlass.nightBackgroundAsset,
      'assets/egypt/bg-home-night-cairo-tower.jpg',
    );
    expect(
      HomeGlass.backgroundAsset(Brightness.light),
      HomeGlass.dayBackgroundAsset,
    );
    expect(
      HomeGlass.backgroundAsset(Brightness.dark),
      HomeGlass.nightBackgroundAsset,
    );
    // Approved seamless hero (Founder approval 2026-12-11): feathered
    // light/dark WebP, 41.5 KB total shipped.
    expect(HomeGlass.heroLightAsset, 'assets/egypt/hero-home-light.webp');
    expect(HomeGlass.heroDarkAsset, 'assets/egypt/hero-home-dark.webp');
    expect(HomeGlass.heroAsset(Brightness.light), HomeGlass.heroLightAsset);
    expect(HomeGlass.heroAsset(Brightness.dark), HomeGlass.heroDarkAsset);
    expect(HomeGlass.heroAlignment(Brightness.light), Alignment.topCenter);
    expect(HomeGlass.heroAlignment(Brightness.dark), Alignment.topCenter);

    // Card glass: white .22 by day, deep purple .38 by night.
    expect(
      HomeGlass.cardTint(false),
      const Color.fromRGBO(255, 255, 255, 0.22),
    );
    expect(HomeGlass.cardTint(true), const Color.fromRGBO(59, 29, 176, 0.38));
    expect(
      HomeGlass.cardBorder(false),
      const Color.fromRGBO(255, 255, 255, 0.70),
    );
    expect(
      HomeGlass.cardBorder(true),
      const Color.fromRGBO(255, 255, 255, 0.30),
    );

    // Text on glass: dark ink by day, white by night.
    expect(HomeGlass.onGlass(false), const Color(0xFF1A1035));
    expect(HomeGlass.onGlass(true), Colors.white);
    expect(HomeGlass.onGlassSecondary(true), const Color(0xFFEDE9FE));

    // Chip / category pill: white .45 by day, deep purple .40 by night.
    expect(
      HomeGlass.chipTint(false),
      const Color.fromRGBO(255, 255, 255, 0.45),
    );
    expect(HomeGlass.chipTint(true), const Color.fromRGBO(59, 29, 176, 0.40));
    expect(HomeGlass.chipText(false), const Color(0xFF1A1035));
    expect(HomeGlass.chipText(true), Colors.white);
    // Location chip edge (cleanliness 3-4): not part of the approved
    // mockup tokens above; pinned so the contrast fix cannot drift.
    expect(
      HomeGlass.locationChipBorder(false),
      const Color.fromRGBO(26, 16, 53, 0.55),
    );
    expect(
      HomeGlass.locationChipBorder(true),
      const Color.fromRGBO(255, 255, 255, 0.55),
    );

    // Active tab: purple .60 + dark ink by day, deep purple .70 + white
    // by night.
    expect(
      HomeGlass.tabActiveTint(false),
      const Color.fromRGBO(91, 61, 240, 0.60),
    );
    expect(
      HomeGlass.tabActiveTint(true),
      const Color.fromRGBO(59, 29, 176, 0.70),
    );
    expect(HomeGlass.tabActiveText(false), const Color(0xFF1A1035));
    expect(HomeGlass.tabActiveText(true), Colors.white);

    // Inactive tab: white .45 + deep-purple text by day, white .14 +
    // lavender text by night.
    expect(
      HomeGlass.tabInactiveTint(false),
      const Color.fromRGBO(255, 255, 255, 0.45),
    );
    expect(
      HomeGlass.tabInactiveTint(true),
      const Color.fromRGBO(255, 255, 255, 0.14),
    );
    expect(HomeGlass.tabInactiveText(false), const Color(0xFF3B1DB0));
    expect(HomeGlass.tabInactiveText(true), const Color(0xFFEDE9FE));

    // Brand wordmark: deep purple by day, white by night.
    expect(HomeGlass.lockupText(false), const Color(0xFF3B1DB0));
    expect(HomeGlass.lockupText(true), Colors.white);
  });

  test('location chip border clears 3:1 on measured hero backgrounds', () {
    double ratio(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    // Hero backgrounds measured from render pixels beside the chip.
    const dayBackgrounds = [
      Color.fromRGBO(237, 217, 253, 1),
      Color.fromRGBO(254, 234, 230, 1),
      Colors.white,
      Color(0xFFEDE9FE),
    ];
    const nightBackgrounds = [
      Color.fromRGBO(81, 57, 149, 1),
      Color(0xFF160E2C),
    ];
    for (final bg in dayBackgrounds) {
      final edge = Color.alphaBlend(HomeGlass.locationChipBorder(false), bg);
      expect(ratio(edge, bg), greaterThanOrEqualTo(3.0), reason: 'day $bg');
    }
    for (final bg in nightBackgrounds) {
      final edge = Color.alphaBlend(HomeGlass.locationChipBorder(true), bg);
      expect(ratio(edge, bg), greaterThanOrEqualTo(3.0), reason: 'night $bg');
    }
  });
}
