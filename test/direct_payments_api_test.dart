import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';

void main() {
  test('RPC failures keep only the machine code', () {
    expect(
      () => directResult({'ok': false, 'code': 'NOT_LIVE'}),
      throwsA(
        isA<DirectPaymentException>().having((e) => e.code, 'code', 'NOT_LIVE'),
      ),
    );
    expect(() => directResult(null), throwsA(isA<DirectPaymentException>()));
  });
  test('merchant methods parse masked fields and opt-in', () async {
    final api = DirectPaymentsApi(
      call: (name, params) async {
        expect(name, 'merchant_list_payment_methods');
        expect(params, {'p_merchant_id': 'merchant'});
        return {
          'ok': true,
          'direct_enabled': false,
          'methods': [
            {
              'id': 'method',
              'kind': 'wallet',
              'payee_masked': '•••XXX',
              'label': null,
            },
          ],
        };
      },
    );
    final methods = await api.methods(merchantId: 'merchant');
    expect(methods.enabled, false);
    expect(methods.methods.single.masked, '•••XXX');
  });
  test(
    'payment actions send server parameter names without alternate flow',
    () async {
      final calls = <String>[];
      final api = DirectPaymentsApi(
        call: (name, params) async {
          calls.add(name);
          expect(params['p_order_id'], 'order');
          return {'ok': true};
        },
      );
      await api.start('order', 'method');
      await api.proposeFee('order', 20);
      await api.driverRespond('order', true);
      await api.customerRespond('order', true);
      await api.markPaid('order');
      await api.confirmReceived('order');
      expect(calls, [
        'start_direct_payment',
        'merchant_propose_delivery_fee',
        'driver_respond_delivery_fee',
        'customer_respond_delivery_total',
        'customer_mark_paid',
        'merchant_confirm_payment_received',
      ]);
    },
  );
  test('refusal propagates, never treated as success', () async {
    final api = DirectPaymentsApi(
      call: (_, _) async => {'ok': false, 'code': 'TOTAL_CHANGED'},
    );
    await expectLater(
      api.payee('order'),
      throwsA(
        isA<DirectPaymentException>().having(
          (e) => e.code,
          'code',
          'TOTAL_CHANGED',
        ),
      ),
    );
  });
}
