// Contrast assertions for the theme.
//
// The expected values here are measurements taken by the UI acceptance keeper
// (contrast-test-spec.md, 11 Dec 2026) and asserted as given. If a measurement
// and this file disagree, the disagreement is the finding - the expected value
// is not adjusted to match. A test that is red for a real reason is
// information; a test bent to fit a measurement is nothing.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_work_requests_page.dart';

// WCAG relative-luminance ratio. computeLuminance ignores alpha, so every
// colour passed in must be opaque: composite a translucent surface over its
// backdrop before measuring, or this returns a confident wrong number. Every
// colour asserted in this file is opaque.
double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  final hi = x > y ? x : y;
  final lo = x > y ? y : x;
  return (hi + 0.05) / (lo + 0.05);
}

/// [fg] painted at [alpha] over [bg]: how a status pill builds its fill from
/// its own ink.
Color _over(Color fg, double alpha, Color bg) => Color.fromARGB(
  255,
  (fg.red * alpha + bg.red * (1 - alpha)).round(),
  (fg.green * alpha + bg.green * (1 - alpha)).round(),
  (fg.blue * alpha + bg.blue * (1 - alpha)).round(),
);

String _hex(Color c) =>
    '#${c.red.toRadixString(16).padLeft(2, '0')}'
    '${c.green.toRadixString(16).padLeft(2, '0')}'
    '${c.blue.toRadixString(16).padLeft(2, '0')}';

void main() {
  final s = AppTheme.darkTheme().colorScheme;

  test('dark onSecondary, onTertiary and onError meet WCAG AA (4.5:1)', () {
    expect(_contrast(s.secondary, s.onSecondary), greaterThanOrEqualTo(4.5));
    expect(_contrast(s.tertiary, s.onTertiary), greaterThanOrEqualTo(4.5));
    expect(_contrast(s.error, s.onError), greaterThanOrEqualTo(4.5));
  });

  test(
    'dark onPrimary is white and as legible as any option on the violet',
    () {
      expect(s.onPrimary, Colors.white);
      final white = _contrast(s.primary, Colors.white);
      final dark = _contrast(s.primary, const Color(0xFF17161C));
      // Brand violet 7C3AED reaches 5.70:1 with white (was 8B5CF6 at
      // 4.23:1, below AA 4.5 for labelLarge 14sp w500 normal text).
      expect(white, greaterThanOrEqualTo(4.5));
      expect(white, greaterThanOrEqualTo(dark - 0.05));
    },
  );

  test('dark violet foreground passes AA (4.5:1) on dark surfaces', () {
    // brandViolet is the fill (white on it 5.70:1) and was also the
    // glyph: as text it measured 2.59:1-3.07:1 on dark surfaces, so the
    // glyph role gets its own token (#1764). It must clear 4.5 on every
    // dark surface the scheme defines.
    final fg = AppColors.brandVioletForeground;
    for (final surface in <Color>[
      s.surface,
      s.surfaceContainerLowest,
      s.surfaceContainerLow,
      s.surfaceContainer,
      s.surfaceContainerHigh,
      s.surfaceContainerHighest,
    ]) {
      expect(_contrast(fg, surface), greaterThanOrEqualTo(4.5));
    }
    expect(s.primaryForeground, AppColors.brandVioletForeground);
  });

  test('light theme is unchanged', () {
    final l = AppTheme.lightTheme().colorScheme;
    expect(l.brightness, Brightness.light);
    expect(l.primaryForeground, l.primary);
  });

  // -- secondary text ----------------------------------------------------
  // Numbers in the comments below are the UI acceptance lane's measurements
  // (contrast-test-spec.md, 11 Dec 2026, at a411fcba), asserted as given under
  // the rule at the top of this file.

  test('textMuted clears AA on every light surface it renders on', () {
    // #5F6672 measures 5.78 on white, 5.27 on brandLavenderSoft and 4.87 on
    // brandLavender. The old #6B7280 measured 4.83 / 4.41 / 4.07: it passed
    // on white and failed on both lavender surfaces, which is the defect
    // this test exists for.
    expect(
      _contrast(AppColors.textMuted, Colors.white),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(AppColors.textMuted, AppColors.brandLavenderSoft),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(AppColors.textMuted, AppColors.brandLavender),
      greaterThanOrEqualTo(4.5),
    );
  });

  // floor = tint at alpha over a black photo, the conservative bound for the
  // approved 1x asset. These are constants, not read from the asset: if the
  // asset is replaced they go stale and the test keeps passing, so whoever
  // swaps the photo must re-derive them.
  const nightCardFloor = Color.fromARGB(255, 22, 11, 67);
  const nightPanelFloor = Color.fromARGB(255, 50, 25, 150);
  const dayCardFloor = Color.fromARGB(255, 167, 140, 124);
  // Their computed luminances are 0.0082, 0.0358 and 0.2843. The panel's
  // 0.0358 is the same tint a note elsewhere records as 0.0355, a rounding
  // difference that does not move the 10.31 ratio.

  test('onGlassSecondary clears AA on the composited glass floors', () {
    // night card floor is brandPurpleDeep .38 over the night asset's black,
    // the night search panel is the same tint at .85 (the one real scrim),
    // and the day card floor is white .22 over the day asset's darkest 1%.
    expect(
      _contrast(HomeGlass.onGlassSecondary(true), nightCardFloor),
      greaterThanOrEqualTo(4.5),
    ); // 15.21
    expect(
      _contrast(HomeGlass.onGlassSecondary(true), nightPanelFloor),
      greaterThanOrEqualTo(4.5),
    ); // 10.31
    expect(
      _contrast(HomeGlass.onGlassSecondary(false), dayCardFloor),
      greaterThanOrEqualTo(4.5),
    ); // 5.72
  });

  test('the light-surface grey is not usable on the night glass floor', () {
    // 3.73: documents why the grey is not an option on glass at all.
    expect(_contrast(const Color(0xFF6B7280), nightCardFloor), lessThan(4.5));
  });

  test('the eight hard-coded greys cannot reappear in the admin widgets', () {
    // A source check, not a colour check: the eight Color(0xFF6B7280)
    // literals (admin_states.dart 23/51/76, admin_page_header.dart 51,
    // admin_kpi_card.dart 75/121/126, admin_home_hero.dart 284) stay on
    // AppColors.textMuted so the app cannot drift back to two greys.
    const files = <String>[
      'lib/features/admin/presentation/widgets/admin_states.dart',
      'lib/features/admin/presentation/widgets/admin_page_header.dart',
      'lib/features/admin/presentation/widgets/admin_kpi_card.dart',
      'lib/features/admin/presentation/widgets/admin_home_hero.dart',
    ];
    final offenders = <String>[];
    for (final path in files) {
      final src = File(path).readAsStringSync();
      if (RegExp(r'Color\(\s*0x[fF]{2}6[bB]7280\s*\)').hasMatch(src)) {
        offenders.add(path);
      }
    }
    expect(offenders, isEmpty, reason: 'hard-coded #6B7280 in $offenders');
  });

  test('night-glass hierarchy is recorded, not approved', () {
    // recorded, not approved: the night-glass secondary (#EDE9FE) sits 1.19
    // from the primary (white) by colour, so on night glass secondary reads
    // as primary. The owner has not chosen yet. If he picks #C4B5FD this
    // line becomes greaterThanOrEqualTo(1.5) and the value changes with it.
    expect(
      _contrast(HomeGlass.onGlass(true), HomeGlass.onGlassSecondary(true)),
      closeTo(1.19, 0.02),
    );
  });
  // -- work-request status pills -----------------------------------------
  // A pill paints its ink at 12% over the card it sits on, and the fill is
  // derived from the ink, so changing one moves both. These pairs are
  // measured rather than assumed: the cancelled pill passed in dark and
  // failed in light, which is what a contrast review that only looks at dark
  // mode buys you. The bar is 4.5 because the label is labelSmall, normal
  // text, not large.
  test('every work-request status pill clears AA in both modes', () {
    for (final entry in <String, ThemeData>{
      'light': AppTheme.lightTheme(),
      'dark': AppTheme.darkTheme(),
    }.entries) {
      final scheme = entry.value.colorScheme;
      final card = scheme.surfaceContainerLowest;
      for (final status in <String>[
        'approved',
        'rejected',
        'cancelled',
        'pending',
      ]) {
        final ink = workRequestStatusColor(scheme, status);
        final fill = _over(ink, 0.12, card);
        expect(
          _contrast(ink, fill),
          greaterThanOrEqualTo(4.5),
          reason:
              '${entry.key} $status: ink ${_hex(ink)} on fill ${_hex(fill)} '
              'is ${_contrast(ink, fill).toStringAsFixed(4)}:1',
        );
      }
    }
  });

  test(
    'the neutral status ink is the secondary-text token, not a new grey',
    () {
      // The cancelled pill's ink was colorScheme.outline, #78767F in light:
      // 3.89:1 on its own fill. It is the secondary-text role, so it takes the
      // token in light and keeps the scheme's outline in dark, where that
      // measures 5.28. Pinned so a third grey cannot appear here.
      expect(
        workRequestStatusColor(AppTheme.lightTheme().colorScheme, 'cancelled'),
        AppColors.textMuted,
      );
      expect(
        workRequestStatusColor(AppTheme.darkTheme().colorScheme, 'cancelled'),
        AppTheme.darkTheme().colorScheme.outline,
      );
    },
  );
}
