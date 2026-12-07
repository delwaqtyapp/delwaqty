import 'package:delwaqty/features/admin/presentation/pages/merchant_delivery_policy_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('blank fields are left out, valid ones typed', () {
    final p = parseDeliveryPolicy(fee: '12.5', minOrder: '', minutes: '40');
    expect(p, {'p_delivery_fee': 12.5, 'p_delivery_time_min': 40});
  });
  test('type comes from the list row, a missing one hides the selector', () {
    expect(
      fulfillmentTypeFromMerchant({'fulfillment_type': 'shipping'}),
      'shipping',
    );
    expect(
      fulfillmentTypeFromMerchant({'fulfillment_type': 'delivery'}),
      'delivery',
    );
    expect(fulfillmentTypeFromMerchant({'id': 'x'}), isNull);
    expect(
      fulfillmentTypeFromMerchant({'fulfillment_type': 'wholesale'}),
      isNull,
    );
    expect(fulfillmentTypeFromMerchant(const {}), isNull);
  });
  test('out of range, non numeric or empty input is refused', () {
    expect(parseDeliveryPolicy(fee: '501', minOrder: '', minutes: ''), isNull);
    expect(parseDeliveryPolicy(fee: '', minOrder: '-1', minutes: ''), isNull);
    expect(parseDeliveryPolicy(fee: '', minOrder: '', minutes: '4'), isNull);
    expect(parseDeliveryPolicy(fee: '', minOrder: '', minutes: '241'), isNull);
    expect(parseDeliveryPolicy(fee: 'abc', minOrder: '', minutes: ''), isNull);
    expect(parseDeliveryPolicy(fee: '', minOrder: '', minutes: ''), isNull);
  });
}
