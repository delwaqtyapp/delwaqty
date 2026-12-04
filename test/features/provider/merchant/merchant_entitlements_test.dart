import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> entitlementsPayload({
  required String dueBucket,
  required String? obligationStatus,
  required bool ledgerCredited,
  required num netDue,
  required num dueDrivers,
  required num duePlatform,
  required num credited,
}) => <String, dynamic>{
  'ok': true,
  'merchant_id': 'm1',
  'merchant_name': 'shop',
  'settlement_model': 'direct',
  'currency': 'EGP',
  'prepaid': {
    'balance': 0,
    'state': {'state': 'open', 'balance': 0, 'debt': 0},
    'ledger': [],
  },
  'platform_ledger': {'balance': 0, 'entries': []},
  'orders': [
    <String, dynamic>{
      'order_id': '11111111-1111-1111-1111-111111111111',
      'order_ref': '11111111',
      'status': 'delivered',
      'payment_method': 'cash',
      'gross': 50,
      'rate': 3,
      'commission': 1.5,
      'net': 48.5,
      'currency': 'EGP',
      'obligation_status': obligationStatus,
      'obligation_amount': 50,
      'ledger_credited': ledgerCredited,
      'due_bucket': dueBucket,
      'created_at': '2026-12-04T06:30:00.000Z',
    },
  ],
  'totals': <String, dynamic>{
    'orders_count': 1,
    'gross_total': 50,
    'commission_total': 1.5,
    'net_total': 48.5,
    'due_drivers': dueDrivers,
    'due_platform': duePlatform,
    'credited': credited,
    'net_due': netDue,
  },
};

void main() {
  group('MerchantEntitlements (730)', () {
    test('parses the R4-M02 payload: net due from the driver', () async {
      final api = DirectPaymentsApi(
        call: (_, _) async => entitlementsPayload(
          dueBucket: 'drivers',
          obligationStatus: 'open',
          ledgerCredited: false,
          netDue: 48.5,
          dueDrivers: 48.5,
          duePlatform: 0,
          credited: 0,
        ),
      );
      final data = await api.entitlements(merchantId: 'm1');
      expect(data.merchantId, 'm1');
      expect(data.settlementModel, 'direct');
      expect(data.totals.netDue, 48.5);
      expect(data.totals.dueDrivers, 48.5);
      expect(data.totals.commissionTotal, 1.5);
      expect(data.orders.single.isDue, isTrue);
      expect(data.orders.single.dueBucket, 'drivers');
      expect(data.orders.single.net, 48.5);
    });

    test('settled order parses as credited, not due', () async {
      final api = DirectPaymentsApi(
        call: (_, _) async => entitlementsPayload(
          dueBucket: 'credited',
          obligationStatus: 'settled',
          ledgerCredited: false,
          netDue: 0,
          dueDrivers: 0,
          duePlatform: 0,
          credited: 48.5,
        ),
      );
      final data = await api.entitlements(merchantId: 'm1');
      expect(data.totals.netDue, 0);
      expect(data.totals.credited, 48.5);
      expect(data.orders.single.isDue, isFalse);
    });

    test('server refusal surfaces the code', () async {
      final api = DirectPaymentsApi(
        call: (_, _) async => <String, dynamic>{
          'ok': false,
          'code': 'NO_MERCHANT',
        },
      );
      expect(
        () => api.entitlements(merchantId: 'nope'),
        throwsA(
          isA<DirectPaymentException>().having(
            (e) => e.code,
            'code',
            'NO_MERCHANT',
          ),
        ),
      );
    });
  });
}
