import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

class _Pg implements Exception {
  _Pg(this.code, this.message);
  final String code;
  final String message;
}

void main() {
  for (final l10n in <AppLocalizations>[
    AppLocalizationsEn(),
    AppLocalizationsAr(),
  ]) {
    test(
      '${l10n.localeName} MERCHANT_CLOSED maps to the closed sentence, not the generic error',
      () {
        final error = _Pg('P0001', 'MERCHANT_CLOSED');
        expect(
          checkoutErrorMessage(l10n, error),
          l10n.checkoutMerchantClosedGeneric,
        );
        expect(
          checkoutErrorMessage(l10n, error),
          isNot(l10n.somethingWentWrong),
        );
        // Any surface rendering through the generic mapper gets the same
        // sentence instead of "something went wrong".
        expect(
          appErrorMessage(l10n, error),
          l10n.checkoutMerchantClosedGeneric,
        );
      },
    );

    test('${l10n.localeName} named closed message carries the store name', () {
      final text = l10n.checkoutMerchantClosed('Test Store');
      expect(text.contains('Test Store'), isTrue);
    });
  }
}
