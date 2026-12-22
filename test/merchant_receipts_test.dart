// 1057's receipts read, parsed. These tests are about what the screen is allowed
// to say, not about layout: a number the server withheld must stay withheld, and
// a method the data does not prove must never be shown as cash.
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a cash-only range keeps the fee total null instead of inventing a 0',
    () {
      final receipts = MerchantReceipts.fromJson({
        'ok': true,
        'merchant_id': 'shop',
        'from': '2026-03-05',
        'to': '2026-03-05',
        'count': 1,
        'total': 30,
        'fee_total': null,
        'currency': 'EGP',
        'receipts': [
          {
            'method': 'cash',
            'amount': 30,
            'currency': 'EGP',
            'order_ref': 'ABCD1234',
            'order_id': 'order-1',
            'occurred_at': '2026-03-05T10:00:00+00:00',
            'source': 'cash_handover',
            'settled_via': 'handoff_confirmed',
            'shortfall': null,
            'delivery_fee': null,
          },
        ],
        'totals': [
          {
            'method': 'cash',
            'currency': 'EGP',
            'amount': 30,
            'count': 1,
            'fee': null,
          },
        ],
        'as_of': '2026-03-05T12:00:00+00:00',
      });

      expect(receipts.feeTotal, isNull);
      expect(receipts.rows.single.deliveryFee, isNull);
      expect(receipts.rows.single.isCash, isTrue);
      expect(receipts.rows.single.amount, 30);
    },
  );

  test(
    'a direct receipt carries its fee, and a mixed-currency range has no total',
    () {
      final receipts = MerchantReceipts.fromJson({
        'ok': true,
        'count': 2,
        'total': null,
        'fee_total': null,
        'currency': null,
        'receipts': [
          {
            'method': 'instapay',
            'amount': 185,
            'currency': 'EGP',
            'order_ref': 'FFFF0001',
            'order_id': 'order-2',
            'occurred_at': '2026-03-01T08:30:00+00:00',
            'source': 'direct_payment',
            'settled_via': null,
            'shortfall': null,
            'delivery_fee': 15,
          },
          {
            'method': 'cash',
            'amount': 30,
            'currency': 'USD',
            'order_ref': 'FFFF0002',
            'order_id': 'order-3',
            'occurred_at': '2026-03-01T09:30:00+00:00',
            'source': 'cash_handover',
            'settled_via': 'handoff_confirmed',
            'shortfall': null,
            'delivery_fee': null,
          },
        ],
        'totals': [
          {
            'method': 'cash',
            'currency': 'USD',
            'amount': 30,
            'count': 1,
            'fee': null,
          },
          {
            'method': 'instapay',
            'currency': 'EGP',
            'amount': 185,
            'count': 1,
            'fee': 15,
          },
        ],
      });

      expect(receipts.total, isNull);
      expect(receipts.feeTotal, isNull);
      expect(receipts.mixedCurrency, isTrue);
      expect(receipts.rows.first.deliveryFee, 15);
      expect(receipts.rows.last.deliveryFee, isNull);
    },
  );

  test('an unproven method stays unknown and is never read as cash', () {
    final row = MerchantReceipt.fromJson({
      'method': 'unknown',
      'amount': 5,
      'currency': 'EGP',
      'order_ref': null,
      'order_id': null,
      'occurred_at': null,
      'source': 'direct_payment',
      'settled_via': null,
      'shortfall': null,
      'delivery_fee': null,
    });

    expect(row.methodProven, isFalse);
    expect(row.isCash, isFalse);
    expect(row.amount, 5);
  });

  test('an empty range is empty and its total stays null, not zero', () {
    final receipts = MerchantReceipts.fromJson({
      'ok': true,
      'count': 0,
      'total': null,
      'fee_total': null,
      'currency': null,
      'receipts': [],
      'totals': [],
    });

    expect(receipts.isEmpty, isTrue);
    expect(receipts.total, isNull);
    expect(receipts.mixedCurrency, isFalse);
  });
  test('a counter sale is money that arrived, and its ref is not an order', () {
    final row = MerchantReceipt.fromJson({
      'method': 'cash',
      'amount': 250,
      'currency': 'EGP',
      'order_ref': '9F3A1C2B',
      'order_id': 'sale-1',
      'occurred_at': '2026-03-05T14:10:00+00:00',
      'source': 'pos_sale',
      'settled_via': null,
      'shortfall': null,
      'delivery_fee': null,
    });

    expect(row.isPos, isTrue);
    expect(row.refIsOrder, isFalse);
    expect(row.isCash, isTrue);
    // 250 is the server's net figure for a 300 sale with a 50 refund. The app
    // reads it; it never subtracts a refund itself.
    expect(row.amount, 250);
    expect(row.settledVia, isNull);
    expect(row.deliveryFee, isNull);
  });

  test('a counter card sale stays unknown instead of being called cash', () {
    final row = MerchantReceipt.fromJson({
      'method': 'unknown',
      'amount': 90,
      'currency': 'EGP',
      'order_ref': '9F3A1C2B',
      'order_id': 'sale-2',
      'occurred_at': '2026-03-05T15:10:00+00:00',
      'source': 'pos_sale',
      'settled_via': null,
      'shortfall': null,
      'delivery_fee': null,
    });

    expect(row.isPos, isTrue);
    expect(row.methodProven, isFalse);
    expect(row.isCash, isFalse);
    expect(row.amount, 90);
  });

  test('a counter-only range has no fee line and still has a total', () {
    final receipts = MerchantReceipts.fromJson({
      'ok': true,
      'count': 1,
      'total': 250,
      'fee_total': null,
      'currency': 'EGP',
      'receipts': [
        {
          'method': 'cash',
          'amount': 250,
          'currency': 'EGP',
          'order_ref': '9F3A1C2B',
          'order_id': 'sale-1',
          'occurred_at': '2026-03-05T14:10:00+00:00',
          'source': 'pos_sale',
          'settled_via': null,
          'shortfall': null,
          'delivery_fee': null,
        },
      ],
      'totals': [
        {
          'method': 'cash',
          'currency': 'EGP',
          'amount': 250,
          'count': 1,
          'fee': null,
        },
      ],
    });

    expect(receipts.feeTotal, isNull);
    expect(receipts.total, 250);
    expect(receipts.rows.single.isPos, isTrue);
    expect(receipts.rows.single.refIsOrder, isFalse);
  });
  test('the held block parses, and is not added to the receipts total', () {
    // Deliberately absent from this file: an assertion that `total` equals the
    // sum of the rows. That is a wallet figure, and this app never recomputes
    // one - the server's number is the number. What these tests guard is what
    // the screen is allowed to say; what the numbers are is guarded by the
    // migration's own assertions.
    final receipts = MerchantReceipts.fromJson({
      'ok': true,
      'count': 0,
      'total': null,
      'fee_total': null,
      'currency': null,
      'receipts': <Map<String, dynamic>>[],
      'totals': <Map<String, dynamic>>[],
      'pending_total': 300,
      'pending': [
        {
          'order_ref': 'ABCD1027',
          'order_id': 'o-27',
          'payer_name': 'أحمد محمود',
          'collected_at': '2026-03-05T06:10:00+00:00',
          'amount': 180,
          'currency': 'EGP',
        },
      ],
    });

    expect(receipts.pending.single.amount, 180);
    expect(receipts.pending.single.payerName, 'أحمد محمود');
    expect(receipts.pending.single.collectedAt, isNotNull);
    expect(receipts.pendingTotal, 300);
    // The held money is not the receipts total: one is what arrived, the other
    // is what has not arrived yet.
    expect(receipts.total, isNull);
    expect(receipts.isEmpty, isTrue);
  });
}
