import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/utils/money_format.dart';

/// Thousands separators on a money figure: "152300.50" is a number a person has
/// to count digits to read, on a screen whose whole job is spotting a figure
/// that looks wrong.
void main() {
  group('groupThousands', () {
    test('groups the whole part and leaves the fraction alone', () {
      expect(groupThousands('152300.50'), '152,300.50');
      expect(groupThousands('1234567'), '1,234,567');
      expect(groupThousands('999'), '999');
      expect(groupThousands('1000'), '1,000');
    });

    test('keeps a negative sign in front of the grouped digits', () {
      expect(groupThousands('-1234.50'), '-1,234.50');
    });

    test('leaves a figure with no whole part untouched', () {
      expect(groupThousands('0.75'), '0.75');
    });
  });
}
