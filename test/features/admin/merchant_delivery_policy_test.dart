import 'package:delwaqty/features/admin/presentation/pages/merchant_delivery_policy_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('blank fields are left out, valid ones typed', () {
    final p = parseDeliveryPolicy(minOrder: '12.5', minutes: '40');
    expect(p, {'p_min_order': 12.5, 'p_delivery_time_min': 40});
  });
  test('no fee parameter is ever produced (1383: fixed platform price)', () {
    final p = parseDeliveryPolicy(minOrder: '50', minutes: '30');
    expect(p, isNotNull);
    expect(p!.containsKey('p_delivery_fee'), isFalse);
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
  test('a blanked field that had a value is a clear, not a no-op', () {
    expect(
      clearedDeliveryPolicyFields(
        minOrder: '',
        minutes: '30',
        initialMinOrder: '50',
        initialMinutes: '30',
      ),
      ['min_order'],
    );
    expect(
      clearedDeliveryPolicyFields(
        minOrder: '50',
        minutes: '',
        initialMinOrder: '',
        initialMinutes: '30',
      ),
      ['delivery_time_min'],
    );
    expect(
      clearedDeliveryPolicyFields(
        minOrder: '50',
        minutes: '30',
        initialMinOrder: '50',
        initialMinutes: '30',
      ),
      isEmpty,
    );
  });
  test('bad fields flag only the two editable fields', () {
    expect(deliveryPolicyBadFields(minOrder: '-1', minutes: '40'), (
      minOrder: true,
      minutes: false,
    ));
    expect(deliveryPolicyBadFields(minOrder: '', minutes: '999'), (
      minOrder: false,
      minutes: true,
    ));
    expect(deliveryPolicyBadFields(minOrder: '', minutes: ''), (
      minOrder: false,
      minutes: false,
    ));
  });
  test('out of range, non numeric or empty input is refused', () {
    expect(parseDeliveryPolicy(minOrder: '-1', minutes: ''), isNull);
    expect(parseDeliveryPolicy(minOrder: '10001', minutes: ''), isNull);
    expect(parseDeliveryPolicy(minOrder: '', minutes: '4'), isNull);
    expect(parseDeliveryPolicy(minOrder: '', minutes: '241'), isNull);
    expect(parseDeliveryPolicy(minOrder: 'abc', minutes: ''), isNull);
    expect(parseDeliveryPolicy(minOrder: '', minutes: ''), isNull);
  });
}
