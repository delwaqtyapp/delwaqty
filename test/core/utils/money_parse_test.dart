import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/utils/money_parse.dart';

void main() {
  group('parseMoneyAmount thousands', () {
    test('the four probe values read as the amounts typed', () {
      expect(parseMoneyAmount('1,000'), 1000);
      expect(parseMoneyAmount('2,500'), 2500);
      expect(parseMoneyAmount('10,000'), 10000);
      expect(parseMoneyAmount('1,200'), 1200);
    });
    test('multi-group and mixed separators', () {
      expect(parseMoneyAmount('1,000,000'), 1000000);
      expect(parseMoneyAmount('1,234,567'), 1234567);
      expect(parseMoneyAmount('1,000.50'), 1000.50);
      expect(parseMoneyAmount('1.000,50'), 1000.50);
      expect(parseMoneyAmount('1.000.000'), 1000000);
    });
  });

  group('parseMoneyAmount decimals', () {
    test('decimal comma and point with one or two digits', () {
      expect(parseMoneyAmount('100'), 100);
      expect(parseMoneyAmount('12,25'), 12.25);
      expect(parseMoneyAmount('12.5'), 12.5);
      expect(parseMoneyAmount('0,50'), 0.5);
      expect(parseMoneyAmount(' 12.5 '), 12.5);
      expect(parseMoneyAmount('.5'), 0.5);
    });
  });

  group('parseMoneyAmount Arabic', () {
    test('Arabic-Indic digits and Arabic separators', () {
      expect(parseMoneyAmount('١٠٠٠'), 1000);
      expect(parseMoneyAmount('١٬٠٠٠'), 1000);
      expect(parseMoneyAmount('١٢٫٢٥'), 12.25);
      expect(parseMoneyAmount('١٬٢٠٠٫٥٠'), 1200.50);
      expect(parseMoneyAmount('١٢٣٫٥'), 123.5);
    });
    test('Persian digits', () {
      expect(parseMoneyAmount('۲۰۰'), 200);
    });
  });

  group('parseMoneyAmount refusals', () {
    test('ambiguous separator shapes are refused, never collapsed', () {
      for (final s in [
        '12,345',
        '1,234',
        '1.234',
        '12,34,56',
        '1,00,000',
        '1234,500',
        '12,',
        '1 000',
      ]) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
    });
    test('mixed separators with a separator inside a group are refused, never throw', () {
      // Regression (HOLD on #1932): _thousandsDigits joined groups without
      // checking they were digits, so '1.0,000.50' built '1.0000' and
      // int.parse threw FormatException inside build instead of refusing.
      for (final s in [
        '1.0,000.50',
        '1,0.000,50',
        '1.2,345.67',
        '1,2.345,67',
      ]) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
    });
    test('ambiguous shape with a leading-zero head is refused', () {
      // Regression (security HOLD 7679598494 on #1932): the ambiguous
      // branch accepted a head starting with 0, so a three-decimal
      // fraction was silently scaled x1000 into thousands:
      // '0,500' read as 500 and '01,200' as 1200.
      for (final s in ['0,500', '0,050', '01,200', '0.500']) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
      // Controls: a real thousands group and real fractions stay.
      expect(parseMoneyAmount('1,200'), 1200);
      expect(parseMoneyAmount('0,50'), 0.5);
      expect(parseMoneyAmount('0,5'), 0.5);
    });
    test('zero, negatives, junk and exponents are refused', () {
      for (final s in ['', '0', '0,00', '-5', 'abc', '1e9', 'NaN', '+5']) {
        expect(parseMoneyAmount(s), isNull, reason: s);
      }
    });
    test('beyond nine digits of pounds is refused', () {
      expect(parseMoneyAmount('1,000,000,000'), isNull);
      expect(parseMoneyAmount('999,999,999'), 999999999);
    });
    test('allowZero keeps zero a real amount', () {
      expect(parseMoneyAmount('0', allowZero: true), 0);
      expect(parseMoneyAmount('0,00', allowZero: true), 0);
      expect(parseMoneyAmount('1,000', allowZero: true), 1000);
    });
  });

  group('formatGroupedMoney', () {
    test('groups thousands and keeps piastres', () {
      expect(formatGroupedMoney(1000), '1,000');
      expect(formatGroupedMoney(1200), '1,200');
      expect(formatGroupedMoney(1234.5), '1,234.50');
      expect(formatGroupedMoney(1000000), '1,000,000');
      expect(formatGroupedMoney(0.5), '0.50');
      expect(formatGroupedMoney(100), '100');
    });
  });
}
