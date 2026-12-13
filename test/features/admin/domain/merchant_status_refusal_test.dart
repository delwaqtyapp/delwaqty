import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/domain/entities/merchant_status_refusal.dart';

void main() {
  group('MerchantStatusRefusal.fromFailure', () {
    test('maps each refusal the RPC raises', () {
      expect(
        MerchantStatusRefusal.fromFailure('Not authenticated'),
        MerchantStatusRefusal.signedOut,
      );
      expect(
        MerchantStatusRefusal.fromFailure('Not authorized'),
        MerchantStatusRefusal.notAuthorized,
      );
      expect(
        MerchantStatusRefusal.fromFailure('Merchant not found'),
        MerchantStatusRefusal.merchantNotFound,
      );
      expect(
        MerchantStatusRefusal.fromFailure('Outside authorized region'),
        MerchantStatusRefusal.outsideRegion,
      );
      expect(
        MerchantStatusRefusal.fromFailure('Invalid merchant status: verified'),
        MerchantStatusRefusal.invalidStatus,
      );
    });

    test('reads the SQLSTATE before the wording', () {
      expect(
        MerchantStatusRefusal.fromFailure(
          'permission denied for function admin_set_merchant_status',
          code: '42501',
        ),
        MerchantStatusRefusal.sessionNotAllowed,
      );
      expect(
        MerchantStatusRefusal.fromFailure('anything at all', code: '28000'),
        MerchantStatusRefusal.signedOut,
      );
    });

    test('compares whole messages, so a longer sentence does not match', () {
      expect(
        MerchantStatusRefusal.fromFailure('Merchant not found in cache'),
        MerchantStatusRefusal.unknown,
      );
      expect(
        MerchantStatusRefusal.fromFailure('Outside authorized region, sorry'),
        MerchantStatusRefusal.unknown,
      );
    });

    test('tolerates case and surrounding whitespace', () {
      expect(
        MerchantStatusRefusal.fromFailure('  merchant NOT found  '),
        MerchantStatusRefusal.merchantNotFound,
      );
    });

    test('falls back to unknown for anything it does not recognise', () {
      expect(
        MerchantStatusRefusal.fromFailure('SocketException: failed'),
        MerchantStatusRefusal.unknown,
      );
      expect(
        MerchantStatusRefusal.fromFailure(''),
        MerchantStatusRefusal.unknown,
      );
    });
  });
}
