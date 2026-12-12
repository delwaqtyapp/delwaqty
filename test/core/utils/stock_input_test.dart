import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/utils/stock_input.dart';

/// The stock field's rule, which both screens share.
///
/// `products.stock_quantity` is nullable and NULL means untracked: always
/// sellable, never decremented. So an empty field must reach the database as
/// "no count given" rather than 0, and a field holding something that is not
/// a whole number must be refused rather than saved as 0.
void main() {
  test('an empty field means no count was given, not zero', () {
    expect(parseStockInput(''), isNull);
    expect(parseStockInput('   '), isNull);
    expect(isStockInputInvalid(''), isFalse);
    expect(isStockInputInvalid('   '), isFalse);
  });

  test('a whole number is read as itself', () {
    expect(parseStockInput('0'), 0);
    expect(parseStockInput(' 12 '), 12);
    expect(isStockInputInvalid('12'), isFalse);
  });

  test('a non-number is refused, never read as zero', () {
    for (final text in ['abc', '2.5', '-', '1e3', '12,5']) {
      expect(parseStockInput(text), isNull, reason: text);
      expect(isStockInputInvalid(text), isTrue, reason: text);
    }
  });
}
