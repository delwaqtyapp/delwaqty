// The payout thousands defect (#3, 2026-12-12) repeated here:
// parseOrderAmount hand-rolled the same replaceAll(',', '.') and read
// a reported transfer of "1,000" as 1.0. Both money fields now read
// through parseMoneyAmount; these tests pin the shared reading on the
// order-payment path.
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/order_payments/customer_order_payments_card.dart';

void main() {
  group('parseOrderAmount thousands separator', () {
    test('a thousands comma groups, never decimals', () {
      expect(parseOrderAmount('1,000'), 1000);
      expect(parseOrderAmount('2,500'), 2500);
      expect(parseOrderAmount('10,000'), 10000);
    });

    test('documented decimal forms still parse', () {
      expect(parseOrderAmount('١٢٣٫٥'), 123.5);
      expect(parseOrderAmount('45,5'), 45.5);
      expect(parseOrderAmount('0.50'), 0.5);
    });

    test('ambiguous amounts are refused, not guessed', () {
      for (final s in ['12,34,56', '1.234', 'abc', '']) {
        expect(parseOrderAmount(s), isNull, reason: s);
      }
    });
  });
}
