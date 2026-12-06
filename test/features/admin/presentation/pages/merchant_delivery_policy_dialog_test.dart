import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/presentation/pages/merchant_delivery_policy_dialog.dart';

/// The delivery-policy dialog used to read fulfillment_type straight from
/// public.merchants, where authenticated has no SELECT, catch the error with an
/// empty catch, and fall back to 'delivery'. A shipping store was shown
/// 'delivery' as though somebody had read it. These tests fail if that
/// fallback comes back: absence has to stay absent, and the dialog has to say
/// so instead of showing a value.

void main() {
  group('merchantFulfillmentType', () {
    test(
      'a row that does not carry the column yields null, never a default',
      () {
        expect(merchantFulfillmentType({'id': 'm1', 'name': 'shop'}), isNull);
      },
    );

    test('a null value yields null', () {
      expect(merchantFulfillmentType({'fulfillment_type': null}), isNull);
    });

    test('an empty value yields null', () {
      expect(merchantFulfillmentType({'fulfillment_type': '   '}), isNull);
    });

    test('a value the app does not know yields null rather than a guess', () {
      expect(merchantFulfillmentType({'fulfillment_type': 'express'}), isNull);
    });

    test('the two real values pass through', () {
      expect(
        merchantFulfillmentType({'fulfillment_type': 'delivery'}),
        'delivery',
      );
      expect(
        merchantFulfillmentType({'fulfillment_type': 'shipping'}),
        'shipping',
      );
      expect(
        merchantFulfillmentType({'fulfillment_type': ' shipping '}),
        'shipping',
      );
    });
  });
}
