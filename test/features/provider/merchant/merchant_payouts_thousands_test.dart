// Defect #3 (list-02-ordered-2026-12-10.md, «بيمنع أوردر أو بيضيّع
// فلوس»): typing "1,000" in the merchant payout amount was parsed as
// 1 EGP because parsePayoutAmount did replaceAll(',', '.') - the
// thousands separator became a decimal point - and the request was
// sent with no confirmation step showing the parsed amount.
// Reproduced live by qa-testing cycle 2143 (red test +1 -3 on
// 23577f82: `1,000` -> 1.0, `2,500` -> 2.5, `10,000` -> 10.0).
//
// The list's requirement: "1,000" is understood as 1000 or refused
// with an error - never sent as 1. The fix reads it as 1000
// (parseMoneyAmount grouping) and shows the parsed amount back for
// confirmation before sending.
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_payouts_page.dart';

void main() {
  group('defect 3: payout thousands separator', () {
    test('control: plain and comma-decimal amounts still parse', () {
      expect(parsePayoutAmount('100'), 100);
      expect(parsePayoutAmount('12.5'), 12.5);
      // Comma as decimal separator is the documented intent (existing
      // suite merchant_payouts_test.dart:12).
      expect(parsePayoutAmount('12,25'), 12.25);
      expect(parsePayoutAmount('0.50'), 0.5);
    });

    test('"1,000" reads as 1000, never as 1', () {
      expect(parsePayoutAmount('1,000'), 1000);
    });

    test('"2,500" reads as 2500, never as 2.5', () {
      expect(parsePayoutAmount('2,500'), 2500);
    });

    test('"10,000" reads as 10000, never as 10', () {
      expect(parsePayoutAmount('10,000'), 10000);
    });

    test('"1,000,000" reads as a million', () {
      expect(parsePayoutAmount('1,000,000'), 1000000);
    });

    test('grouped thousands keep their piastres', () {
      expect(parsePayoutAmount('1,000.50'), 1000.50);
    });

    test('broken groupings are refused, not guessed', () {
      for (final s in ['12,34,56', '1234,567', '1,0000', '1.234']) {
        expect(parsePayoutAmount(s), isNull, reason: s);
      }
    });
  });
}
