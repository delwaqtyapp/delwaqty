import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/domain/entities/merchant_status_refusal.dart';

void main() {
  group('MerchantStatusRefusal.fromMessage', () {
    test('maps each refusal the RPC raises', () {
      expect(
        MerchantStatusRefusal.fromMessage('Not authenticated'),
        MerchantStatusRefusal.signedOut,
      );
      expect(
        MerchantStatusRefusal.fromMessage('Not authorized'),
        MerchantStatusRefusal.notAuthorized,
      );
      expect(
        MerchantStatusRefusal.fromMessage('Merchant not found'),
        MerchantStatusRefusal.merchantNotFound,
      );
      expect(
        MerchantStatusRefusal.fromMessage('Outside authorized region'),
        MerchantStatusRefusal.outsideRegion,
      );
      expect(
        MerchantStatusRefusal.fromMessage('Invalid merchant status: verified'),
        MerchantStatusRefusal.invalidStatus,
      );
    });

    test('reads the message through the exception wrapper', () {
      expect(
        MerchantStatusRefusal.fromMessage(
          'AdminException: Outside authorized region',
        ),
        MerchantStatusRefusal.outsideRegion,
      );
    });

    test('falls back to unknown for anything it does not recognise', () {
      expect(
        MerchantStatusRefusal.fromMessage('SocketException: failed'),
        MerchantStatusRefusal.unknown,
      );
      expect(
        MerchantStatusRefusal.fromMessage(''),
        MerchantStatusRefusal.unknown,
      );
    });
  });
}
