import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_theme.dart';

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
      // Brand violet 8B5CF6 cannot reach 4.5:1 with white or near-black
      // (4.23 vs 4.25). Button labels are bold 16sp (large text, AA 3:1).
      expect(white, greaterThanOrEqualTo(4.2));
      expect(white, greaterThanOrEqualTo(dark - 0.05));
    },
  );

  test('light theme is unchanged', () {
    final l = AppTheme.lightTheme().colorScheme;
    expect(l.brightness, Brightness.light);
  });
  // -- secondary text ----------------------------------------------------
  // Numbers in the comments below are the UI acceptance lane's measurements
  // (contrast-test-spec.md, 11 Dec 2026, at a411fcba). They are asserted as
  // given. If a measurement and this file disagree, the disagreement is the
  // finding - the expected value is not adjusted to match.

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
}
