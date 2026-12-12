import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/utils/money_parse.dart';

void main() {
  group('parseMoneyAmount thousands grouping', () {
    test('a thousands comma groups, never decimals', () {
      expect(parseMoneyAmount('1,000'), 1000);
      expect(parseMoneyAmount('2,500'), 2500);
      expect(parseMoneyAmount('10,000'), 10000);
      expect(parseMoneyAmount('1,000,000'), 1000000);
      expect(parseMoneyAmount('100,000'), 100000);
      // Three digits after the comma cannot be a money decimal (money
      // carries two), so the grouping is the only reading.
      expect(parseMoneyAmount('1,234'), 1234);
    });

    test('grouped thousands keep a dot fraction', () {
      expect(parseMoneyAmount('1,000.50'), 1000.50);
      expect(parseMoneyAmount('1,000,000.99'), 1000000.99);
    });

    test('the Arabic thousands separator groups the same way', () {
      expect(parseMoneyAmount('1٬000'), 1000);
      expect(parseMoneyAmount('١٬٠٠٠'), 1000);
    });
  });

  group('parseMoneyAmount plain and decimal forms', () {
    test('plain integers and dot decimals parse', () {
      expect(parseMoneyAmount('100'), 100);
      expect(parseMoneyAmount('1000000'), 1000000);
      expect(parseMoneyAmount('12.5'), 12.5);
      expect(parseMoneyAmount('0.50'), 0.5);
      expect(parseMoneyAmount(' 12.5 '), 12.5);
    });

    test('a comma with one or two digits after it is a decimal comma', () {
      expect(parseMoneyAmount('12,25'), 12.25);
      expect(parseMoneyAmount('45,5'), 45.5);
      expect(parseMoneyAmount('0,50'), 0.5);
      expect(parseMoneyAmount('1,00'), 1);
    });

    test('Arabic-Indic digits and the Arabic decimal separator parse', () {
      expect(parseMoneyAmount('١٢٣٫٥'), 123.5);
      expect(parseMoneyAmount('١٠٠٠'), 1000);
      expect(parseMoneyAmount('۱۲٫۵'), 12.5);
    });
  });

  group('parseMoneyAmount refuses instead of guessing', () {
    test('broken groupings are refused', () {
      for (final s in [
        '12,34,56',
        '1234,567',
        '1,0000',
        '1,00,000',
        ',500',
        '500,',
        '1,,000',
      ]) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
    });

    test('more than two decimals is refused', () {
      for (final s in ['1.234', '1.000', '12.345', '1,000.500']) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
    });

    test('junk, signs and empty fractions are refused', () {
      for (final s in [
        '',
        ' ',
        'abc',
        '-5',
        '+5',
        '12.',
        '.5',
        '1 000',
        '1.2.3',
        'NaN',
        'Infinity',
        '1e3',
      ]) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
    });

    test('a comma inside the fraction is refused, never thrown', () {
      // The fraction is digits only. Length alone would hand
      // num.parse a string it throws FormatException on, and no
      // caller catches it - the daily-target dialog parses in build.
      for (final s in ['1.,5', '1.5,', '1,000.,5', '12,5.']) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
    });

    test('the Arabic thousands separator groups and only groups', () {
      expect(parseMoneyAmount('1٬000'), 1000);
      expect(parseMoneyAmount('1٬000٬000'), 1000000);
      // A short tail after ٬ is a broken grouping, not a decimal:
      // the Arabic decimal separator is ٫, so 12٬34 must not read
      // as 12.34.
      for (final s in ['12٬34', '1٬5', '1٬00']) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
    });

    test('zero reads as zero; refusing zero is the caller rule', () {
      expect(parseMoneyAmount('0'), 0);
      expect(parseMoneyAmount('0,00'), 0);
    });
  });
}
