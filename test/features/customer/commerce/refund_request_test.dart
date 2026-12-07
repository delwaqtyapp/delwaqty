import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/data/refund_requests_api.dart';

// The customer return path is gone (1124): a customer cannot ask for a refund
// once the order has been handed over, and the app no longer offers the form.
// What still runs is the admin queue, and these are its two primitives.
void main() {
  group('unwrapRefundResult', () {
    test('returns the map when ok', () {
      expect(unwrapRefundResult({'ok': true, 'code': 'OK'})['code'], 'OK');
    });
    test('throws the server code when refused', () {
      expect(
        () => unwrapRefundResult({'ok': false, 'code': 'WINDOW_EXPIRED'}),
        throwsA(
          isA<RefundException>().having(
            (e) => e.code,
            'code',
            'WINDOW_EXPIRED',
          ),
        ),
      );
    });
    test('throws a named code rather than null when the server omits one', () {
      expect(
        () => unwrapRefundResult({'ok': false}),
        throwsA(
          isA<RefundException>().having((e) => e.code, 'code', 'UNKNOWN'),
        ),
      );
    });
  });
}
