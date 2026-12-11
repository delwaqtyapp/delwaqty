import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_theme.dart';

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
}
