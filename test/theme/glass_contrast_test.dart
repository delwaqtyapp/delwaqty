import 'dart:math' as math;

import 'package:delwaqty/core/theme/app_glass.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A glass card sitting on the hero photograph has to keep its text readable.
///
/// The photograph's extremes are the two points a card can end up over in
/// `assets/egypt/home_hero_daylight.webp`: the sky (#52C4ED) and the horizon
/// glow (#FEE0AD). Each fill is composited over both, and the theme's own
/// onSurface is measured against the result.
///
/// This is arithmetic on the token colours, not a rendering, so it runs on a
/// machine with no Flutter toolchain, it does not need a golden to be
/// regenerated, and it fails the day a palette change quietly drops a card
/// below the floor.
void main() {
  const sky = Color(0xFF52C4ED);
  const horizon = Color(0xFFFEE0AD);
  const floor = 4.5;

  group('glass over the hero photograph', () {
    test('light: onSurface stays above the floor over both photo extremes', () {
      final text = AppTheme.lightTheme().colorScheme.onSurface;
      for (final photo in <Color>[sky, horizon]) {
        final card = _composite(AppGlass.fillOverImage(Brightness.light), photo);
        expect(
          _contrast(text, card),
          greaterThanOrEqualTo(floor),
          reason: 'light over-photo card measured ${_contrast(text, card).toStringAsFixed(2)}:1 over $photo',
        );
      }
    });

    test('dark: onSurface stays above the floor over both photo extremes', () {
      final text = AppTheme.darkTheme().colorScheme.onSurface;
      for (final photo in <Color>[sky, horizon]) {
        final card = _composite(AppGlass.fillOverImage(Brightness.dark), photo);
        expect(
          _contrast(text, card),
          greaterThanOrEqualTo(floor),
          reason: 'dark over-photo card measured ${_contrast(text, card).toStringAsFixed(2)}:1 over $photo',
        );
      }
    });

    test('dark: the worst pixel measured from the dusk render stays above the floor', () {
      // The two extremes are colours chosen by hand. This one is measured: the
      // card was rendered over the real dusk hero photograph and the brightest
      // pixel inside it was (241, 159, 83). That is brighter than either
      // extreme, so it is the sample that decides. A guard that samples only
      // colours we picked tests what we hoped for, not what the photo does.
      const measuredWorst = Color(0xFFF19F53); // (241, 159, 83)
      final text = AppTheme.darkTheme().colorScheme.onSurface;
      final card =
          _composite(AppGlass.fillOverImage(Brightness.dark), measuredWorst);
      expect(
        _contrast(text, card),
        greaterThanOrEqualTo(floor),
        reason: 'dark over-photo card measured '
            '${_contrast(text, card).toStringAsFixed(2)}:1 over the rendered '
            'worst pixel $measuredWorst',
      );
      expect(_luminance(card), lessThan(_luminance(measuredWorst)));
    });

    test('the dark over-photo fill darkens the photo rather than tinting it', () {
      for (final photo in <Color>[sky, horizon]) {
        final card = _composite(AppGlass.fillOverImage(Brightness.dark), photo);
        expect(_luminance(card), lessThan(_luminance(photo)));
      }
    });

    test('the dark over-photo fill is at least 65% opaque', () {
      // 55% measures 3.52:1 over the horizon glow against the theme's
      // onSurface: a failure one palette change away. The floor is on the token
      // itself so thinning it fails here first.
      expect(_alpha(AppGlass.fillOverImage(Brightness.dark)) / 255,
          greaterThanOrEqualTo(0.65 - 0.005));
    });
  });
}

/// Alpha-composite an opaque-or-translucent [fill] over an opaque [background].
Color _composite(Color fill, Color background) {
  final a = _alpha(fill) / 255.0;
  int mix(int f, int b) => (a * f + (1 - a) * b).round();
  return Color.fromARGB(
    255,
    mix(_red(fill), _red(background)),
    mix(_green(fill), _green(background)),
    mix(_blue(fill), _blue(background)),
  );
}

/// WCAG relative luminance of an opaque colour.
double _luminance(Color color) {
  double channel(int value) {
    final s = value / 255.0;
    return s <= 0.03928
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(_red(color)) +
      0.7152 * channel(_green(color)) +
      0.0722 * channel(_blue(color));
}

/// WCAG contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

// Channel access goes through Color.value: it is deprecated on newer SDKs and
// still present on the one this repo builds with, and reading the packed ARGB
// keeps this file compiling on both without pulling in a widget binding.
// ignore: deprecated_member_use
int _argb(Color color) => color.value;
int _alpha(Color color) => (_argb(color) >> 24) & 0xFF;
int _red(Color color) => (_argb(color) >> 16) & 0xFF;
int _green(Color color) => (_argb(color) >> 8) & 0xFF;
int _blue(Color color) => _argb(color) & 0xFF;
