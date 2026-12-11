import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';

/// Two checkout refusals that told the customer something untrue.
///
/// 1. A closed shop raised MERCHANT_CLOSED, which the mapping's alternation did
///    not list, so it fell through to "Something went wrong. Please try again."
///    The store is not broken and retrying does not help.
/// 2. DELIVERY_OUT_OF_ZONE said "This store doesn't deliver to this address",
///    which is a claim about the merchant's policy. The server's only fact is
///    that the distance from the merchant's own pin exceeds the largest active
///    radius - false whenever the pin is wrong or the customer's point is a
///    geocoding artefact.
class _Refusal implements Exception {
  _Refusal(this.message);

  final String message;

  @override
  String toString() => message;
}

void main() {
  final en = AppLocalizationsEn();
  final ar = AppLocalizationsAr();

  group('a closed shop is not "something went wrong"', () {
    for (final code in [
      'MERCHANT_CLOSED',
      'MERCHANT_UNAVAILABLE',
      'MERCHANT_BUSY',
    ]) {
      test('$code maps to the closed-shop sentence', () {
        final text = checkoutErrorMessage(en, _Refusal(code));
        expect(text, en.checkoutMerchantClosed);
        expect(text, isNot(en.somethingWentWrong));
      });
    }

    test('and it is Arabic in Arabic', () {
      expect(
        checkoutErrorMessage(ar, _Refusal('MERCHANT_CLOSED')),
        ar.checkoutMerchantClosed,
      );
      expect(
        checkoutErrorMessage(ar, _Refusal('MERCHANT_CLOSED')),
        isNot(ar.somethingWentWrong),
      );
    });
  });

  group('the out-of-zone refusal claims only what the server knows', () {
    test('it does not assert the store refuses this address', () {
      final text = checkoutErrorMessage(en, _Refusal('DELIVERY_OUT_OF_ZONE'));
      expect(text, en.checkoutDeliveryOutOfZone);
      expect(text.toLowerCase(), isNot(contains("store doesn't deliver")));
      expect(text.toLowerCase(), contains('couldn'));
    });

    test('and it is Arabic in Arabic', () {
      final text = checkoutErrorMessage(ar, _Refusal('DELIVERY_OUT_OF_ZONE'));
      expect(text, ar.checkoutDeliveryOutOfZone);
      expect(text, isNot(contains('هذا المتجر لا يوصّل')));
    });
  });
}
