import 'package:delwaqty/features/admin/presentation/pages/merchant_delivery_policy_dialog.dart';
import 'package:flutter/material.dart';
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

  // 1408: the refusal is a returned payload, not a thrown error, and REFUSAL IS THE DEFAULT.
  // The first cut branched on "the blocked list is non-empty" and fell through to the success
  // snackbar for everything else, so every shape below except the last told the admin the terms
  // were saved. These four cases are the shapes that used to lie.
  test('a refusal payload yields the store names', () {
    final refusal = {
      'ok': false,
      'code': 'FULFILLMENT_CHANGE_BLOCKED',
      'blocked': [
        {
          'checkout_group_id': 'g1',
          'started_at': '2026-12-19T20:00:00Z',
          'stores': [
            {'merchant_id': 'm1', 'merchant_name': 'zz-store-a'},
            {'merchant_id': 'm2', 'merchant_name': 'zz-store-b'},
          ],
        },
      ],
    };
    final outcome = deliveryPolicySaveOutcome(refusal);
    expect(outcome.saved, isFalse);
    expect(outcome.blockedStoreNames, ['zz-store-a', 'zz-store-b']);
  });

  test('ok:false with an empty blocked list is still a refusal', () {
    final outcome = deliveryPolicySaveOutcome({
      'ok': false,
      'code': 'FULFILLMENT_CHANGE_BLOCKED',
      'blocked': <Object>[],
    });
    expect(outcome.saved, isFalse);
    expect(outcome.blockedStoreNames, isEmpty);
  });

  test('another refusal code is a refusal, not a save', () {
    final outcome = deliveryPolicySaveOutcome({
      'ok': false,
      'code': 'DELIVERY_FEE_FIXED',
    });
    expect(outcome.saved, isFalse);
    expect(outcome.blockedStoreNames, isEmpty);
  });

  test('a payload with no ok key is a refusal, not a save', () {
    // the pre-1408 shape: four keys, no discriminator. It cannot be proven to be a save.
    final outcome = deliveryPolicySaveOutcome({
      'fulfillment_type': 'delivery',
      'delivery_fee': 15,
      'min_order': 0,
      'delivery_time_min': 30,
    });
    expect(outcome.saved, isFalse);
  });

  test('a refusal whose names are all blank is a refusal with no names', () {
    final outcome = deliveryPolicySaveOutcome({
      'ok': false,
      'code': 'FULFILLMENT_CHANGE_BLOCKED',
      'blocked': [
        {
          'stores': [
            {'merchant_id': 'm1', 'merchant_name': '   '},
          ],
        },
      ],
    });
    expect(outcome.saved, isFalse);
    expect(outcome.blockedStoreNames, isEmpty);
  });

  test('a payload that is not a map at all is a refusal', () {
    expect(deliveryPolicySaveOutcome(null).saved, isFalse);
    expect(deliveryPolicySaveOutcome('ok').saved, isFalse);
  });

  test('only ok:true is a save, and it carries no names', () {
    final outcome = deliveryPolicySaveOutcome({
      'ok': true,
      'fulfillment_type': 'shipping',
      'delivery_fee': 15,
      'min_order': 0,
      'delivery_time_min': 30,
      'blocked': <Object>[],
    });
    expect(outcome.saved, isTrue);
    expect(outcome.blockedStoreNames, isEmpty);
  });

  testWidgets('the blocked dialog shows every store name', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FulfillmentBlockedDialog(
          title: 'Could not update delivery terms',
          storeNames: ['zz-store-a', 'zz-store-b'],
        ),
      ),
    );
    expect(find.text('Could not update delivery terms'), findsOneWidget);
    expect(find.text('zz-store-a'), findsOneWidget);
    expect(find.text('zz-store-b'), findsOneWidget);
  });
}
