// Every figure `formatMoney` prints is Latin digits, whatever locale is in
// effect.
//
// The app prints Latin digits on every surface by the 12-07 rule, and that
// rule is why `money_format.dart` does no digit conversion of its own: the
// digits it emits come from `toString()`. The change that would break this is
// not a caller passing Arabic-Indic digits in - `formatMoney` takes a `num`,
// so there is no string entry point for one to arrive at - it is someone
// inside the formatter reaching for `NumberFormat.currency`, which is already
// a dependency, is one line, and emits Arabic-Indic digits under an Arabic
// locale while passing every other test in this repo.
//
// So the guard pins the output, in both app locales, with the failure naming
// the locale, the amount and the digit that was found - a message that says
// only "expected Latin digits" leaves the next person to find which change did
// it.

import 'package:delwaqty/core/utils/money_format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

/// Amounts that exercise both shapes the formatter prints - whole figures with
/// no decimal point, figures at the currency's full decimals - plus the edges
/// that round.
const List<num> _amounts = <num>[
  0,
  1,
  3.33,
  12.5,
  33.35,
  999.99,
  1234.56,
  1234567,
  -7.5,
  0.005,
  1.005,
];

/// The first digit in [text] that is not `0`-`9`, described well enough to
/// identify the digit set, or null when every digit is Latin.
String? _firstNonLatinDigit(String text) {
  for (final int rune in text.runes) {
    final bool latin = rune >= 0x30 && rune <= 0x39;
    if (latin) continue;
    final String set;
    if (rune >= 0x0660 && rune <= 0x0669) {
      set = 'Arabic-Indic';
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      set = 'Extended Arabic-Indic (Persian)';
    } else if (rune >= 0x0966 && rune <= 0x096F) {
      set = 'Devanagari';
    } else {
      continue; // A separator or a sign, not a digit.
    }
    return 'U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')} '
        '($set ${String.fromCharCode(rune)})';
  }
  return null;
}

/// The first character in [text] that is not a Latin digit, a `.`, a `,` or a
/// `-`, described well enough to identify it, or null when the figure is plain.
///
/// Kept separate from the digit check on purpose: a figure printed `1٬234.56` -
/// Latin digits, Arabic separators - passes a digits-only guard and still is
/// not the thing the rule wants. One message per property tells the next
/// person which of the two broke.
String? _firstForeignSeparator(String text) {
  for (final int rune in text.runes) {
    final bool plain =
        (rune >= 0x30 && rune <= 0x39) ||
        rune == 0x2E || // .
        rune == 0x2C || // ,
        rune == 0x2D; // -
    if (plain) continue;
    final String? name = switch (rune) {
      0x066B => 'Arabic decimal separator',
      0x066C => 'Arabic thousands separator',
      0x00A0 => 'no-break space',
      0x202F => 'narrow no-break space',
      0x200F => 'right-to-left mark',
      _ => null,
    };
    if (name == null) continue;
    return 'U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')} '
        '($name ${String.fromCharCode(rune)})';
  }
  return null;
}

void main() {
  // `ar` alone is not enough: intl's generic `ar` carries Latin digits, and
  // `ar_EG` - the locale of the market this app sells in - carries
  // Arabic-Indic ones. A formatter that follows the ambient locale is one
  // `toLanguageTag()` away from picking the second.
  for (final String locale in <String>['en', 'ar', 'ar_EG', 'ar-EG']) {
    test('formatMoney prints Latin digits with the "$locale" locale in effect', () {
      final String? previous = Intl.defaultLocale;
      Intl.defaultLocale = locale;
      addTearDown(() => Intl.defaultLocale = previous);

      for (final num amount in _amounts) {
        for (final String currency in <String>['EGP', 'USD']) {
          final String text = formatMoney(amount, currency: currency);
          final String? offending = _firstNonLatinDigit(text);
          expect(
            offending,
            isNull,
            reason:
                'locale "$locale", amount $amount, currency $currency printed '
                '"$text", which carries $offending. Money is Latin digits on '
                'every surface (the 12-07 rule), so a formatter that follows '
                'the locale - `NumberFormat.currency` does - breaks the rule '
                'for every figure in the app at once.',
          );
        }
      }
    });
  }

  for (final String locale in <String>['en', 'ar', 'ar_EG', 'ar-EG']) {
    test('formatMoney prints "." and "," as separators with the "$locale" '
        'locale in effect', () {
      final String? previous = Intl.defaultLocale;
      Intl.defaultLocale = locale;
      addTearDown(() => Intl.defaultLocale = previous);

      for (final num amount in _amounts) {
        for (final String currency in <String>['EGP', 'USD']) {
          final String text = formatMoney(amount, currency: currency);
          final String? offending = _firstForeignSeparator(text);
          expect(
            offending,
            isNull,
            reason:
                'locale "$locale", amount $amount, currency $currency printed '
                '"$text", which carries $offending. A figure reads as money in '
                'this app when its separators are "." and "," - Latin digits '
                'with Arabic separators look wrong to the customer who reads '
                'the digits, and pass a digits-only check.',
          );
        }
      }
    });
  }
}
