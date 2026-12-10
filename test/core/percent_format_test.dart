import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/utils/percent_format.dart';

void main() {
  test('english keeps the sign after the digits and adds no bidi marks', () {
    expect(formatPercent(0.25), '25%');
    expect(formatPercent(1), '100%');
    expect(formatPercent(0), '0%');
    expect(formatPercent(0.255), '26%');
    expect(formatPercent(-0.25), '-25%');
    expect(formatPercent(0.25).contains('\u200E'), isFalse);
  });

  test('arabic carries the bidi marks the symbol needs', () {
    final String ar = formatPercent(0.25, locale: 'ar');
    expect(
      ar.contains('\u200E'),
      isTrue,
      reason:
          'the Arabic percent symbol is LRM-wrapped in the locale data; '
          'a result without the marks is a hand-built string again',
    );
    expect(ar.replaceAll('\u200E', ''), '25%');
  });

  test('digits stay Latin in both languages', () {
    for (final String locale in ['en', 'ar']) {
      final String out = formatPercent(0.42, locale: locale);
      expect(out.replaceAll('\u200E', ''), '42%', reason: 'locale $locale');
    }
  });

  test('null and non-finite render as the caller asked, never as NaN', () {
    expect(formatPercent(null), '');
    expect(formatPercent(null, whenNull: '—'), '—');
    expect(formatPercent(double.nan), '');
    expect(formatPercent(double.infinity), '');
  });
}
