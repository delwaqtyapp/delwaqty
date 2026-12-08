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

/// What a translucent fill actually paints, over whatever is behind it.
/// GlassCard's fill and border are both composites, so neither can be
/// measured from the token on its own.
Color _over(Color fill, double alpha, Color behind) =>
    Color.alphaBlend(fill.withValues(alpha: alpha), behind);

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

  group('dark GlassCard, the surface twenty pages actually paint', () {
    // glass_card.dart:32-34 fills with surfaceContainerHighest at 0.4 and
    // :36 borders with outline at 0.15, both over the scaffold colour. The
    // pairs above this group are token-against-token and pass; the widget
    // every screen uses is a composite and was never measured.
    final field = s.surface;
    final card = _over(s.surfaceContainerHighest, 0.4, field);
    final border = _over(s.outline, 0.15, card);

    test('text on the card clears AA', () {
      expect(_contrast(s.onSurface, card), greaterThanOrEqualTo(4.5));
      expect(_contrast(s.onSurfaceVariant, card), greaterThanOrEqualTo(4.5));
    });

    test('40% white and textMuted are not body ink on a dark card', () {
      final fortyWhite = _over(Colors.white, 0.4, card);
      expect(
        _contrast(fortyWhite, card),
        lessThan(4.5),
        reason:
            'white at 40% is 3.7:1 on this card; if it ever clears 4.5 '
            'the ink rule can be relaxed',
      );
      expect(
        _contrast(AppColors.textMuted, card),
        lessThan(4.5),
        reason: 'textMuted is a light-theme ink and measures 3.1:1 here',
      );
    });

    test('the card edge is recorded, and must not get worse', () {
      // WCAG 1.4.11 asks 3.0:1 for a component boundary. Measured, the card
      // is 1.13:1 against the field and its border 1.25:1 against the card,
      // so on every dark screen the boxes stop being boxes and read as one
      // dark field with floating text. The fix is raising the GlassCard
      // border alpha (outline 0.15 -> 0.70 measures 3.09:1), which is a
      // visual change and waits for the owner's approval on the set. These
      // floors are the ratchet: the edge may not drift worse in silence.
      expect(
        _contrast(card, field),
        greaterThanOrEqualTo(1.05),
        reason: 'card vs field; WCAG target is 3.0, blocked on the border',
      );
      expect(
        _contrast(border, card),
        greaterThanOrEqualTo(1.10),
        reason: 'border vs card; WCAG target is 3.0, blocked on the border',
      );
    });
  });
}
