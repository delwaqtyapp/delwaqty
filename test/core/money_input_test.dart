import 'package:delwaqty/core/utils/money_input.dart';
import 'package:flutter_test/flutter_test.dart';

// A wallet top-up cannot be credited for an amount that is not a number.
//
// The guard this replaces was `amount == null || amount <= 0`, which let NaN
// and Infinity through, so the tests below refuse each one on its own rather
// than leaning on a negative case: the whole defect is that NaN is neither
// positive nor negative, so a test that only checks a negative number proves
// nothing about it.
void main() {
  group('the guard this replaces passes what it was meant to refuse', () {
    test('NaN passes a null-and-sign check', () {
      final double nan = double.tryParse('NaN')!;
      // Exactly the old expression: null is impossible here because the value
      // parsed, and `nan <= 0` is false because every comparison with NaN is.
      final bool oldGuardRefused = nan <= 0;
      expect(oldGuardRefused, isFalse, reason: 'NaN is not <= 0');
    });

    test('Infinity passes a null-and-sign check', () {
      final double infinity = double.tryParse('Infinity')!;
      expect(infinity <= 0, isFalse, reason: 'Infinity is greater than zero');
    });
  });

  group('moneyInputProblem names the reason', () {
    test('NaN is notFinite, not notPositive', () {
      expect(moneyInputProblem('NaN'), MoneyInputProblem.notFinite);
      // Dart's parse is case-sensitive for this literal, so the lower-case form
      // is not a number at all. Both are refused; they are refused for
      // different, named reasons.
      expect(moneyInputProblem('nan'), MoneyInputProblem.notANumber);
    });

    test('Infinity is notFinite', () {
      expect(moneyInputProblem('Infinity'), MoneyInputProblem.notFinite);
      expect(moneyInputProblem('+Infinity'), MoneyInputProblem.notFinite);
      expect(moneyInputProblem('infinity'), MoneyInputProblem.notANumber);
    });

    test('-Infinity is notFinite, not notPositive', () {
      expect(moneyInputProblem('-Infinity'), MoneyInputProblem.notFinite);
    });

    test('a negative amount is notPositive', () {
      expect(moneyInputProblem('-5'), MoneyInputProblem.notPositive);
      expect(moneyInputProblem('-0.01'), MoneyInputProblem.notPositive);
    });

    test('zero is notPositive', () {
      expect(moneyInputProblem('0'), MoneyInputProblem.notPositive);
      expect(moneyInputProblem('0.00'), MoneyInputProblem.notPositive);
    });

    test('an empty field is empty', () {
      expect(moneyInputProblem(''), MoneyInputProblem.empty);
      expect(moneyInputProblem('   '), MoneyInputProblem.empty);
    });

    test('text that is not a number is notANumber', () {
      expect(moneyInputProblem('abc'), MoneyInputProblem.notANumber);
      expect(moneyInputProblem('1,5,2'), MoneyInputProblem.notANumber);
    });

    test('a real amount has no problem', () {
      expect(moneyInputProblem('12'), isNull);
      expect(moneyInputProblem('12.50'), isNull);
      expect(moneyInputProblem(' 0.01 '), isNull);
      expect(moneyInputProblem('0,50'), isNull);
      expect(moneyInputProblem('1,000'), isNull);
      expect(moneyInputProblem('١٠٠'), isNull);
    });

    test('a bare comma is not a number', () {
      expect(moneyInputProblem(','), MoneyInputProblem.notANumber);
    });
  });

  group('moneyInputBlurProblem flags on leaving the field', () {
    test('an empty field flags nothing on blur', () {
      expect(moneyInputBlurProblem(''), isNull);
      expect(moneyInputBlurProblem('   '), isNull);
    });

    test('a usable amount flags nothing on blur', () {
      expect(moneyInputBlurProblem('12'), isNull);
      expect(moneyInputBlurProblem('12,50'), isNull);
      expect(moneyInputBlurProblem('1,000'), isNull);
    });

    test('an unfinished amount is flagged where it was typed', () {
      // The separator was typed and the fraction never was: this is the
      // shape that used to read at submit exactly like an empty field.
      expect(moneyInputBlurProblem('12.'), MoneyInputProblem.notANumber);
      expect(moneyInputBlurProblem('12,'), MoneyInputProblem.notANumber);
      expect(moneyInputBlurProblem(','), MoneyInputProblem.notANumber);
    });

    test('zero and refused groupings are flagged on blur too', () {
      expect(moneyInputBlurProblem('0'), MoneyInputProblem.notPositive);
      expect(moneyInputBlurProblem('12,345'), MoneyInputProblem.notANumber);
    });
  });

  group('parseMoneyInput', () {
    test('returns the amount for a usable value', () {
      expect(parseMoneyInput('12.50'), 12.5);
      expect(parseMoneyInput(' 7 '), 7.0);
      expect(parseMoneyInput('0,50'), 0.5);
      expect(parseMoneyInput('1,000'), 1000.0);
      expect(parseMoneyInput('١٠٠'), 100.0);
    });

    test('returns null for every refused value', () {
      for (final String raw in <String>[
        '',
        'abc',
        'NaN',
        'Infinity',
        '-Infinity',
        '0',
        '-3',
      ]) {
        expect(parseMoneyInput(raw), isNull, reason: 'refused: "$raw"');
      }
    });
  });
}
