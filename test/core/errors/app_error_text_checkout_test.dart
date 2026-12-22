import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// INSUFFICIENT_WALLET_BALANCE reaches the customer through two paths: the
/// checkout snackbar and every caller rendering checkoutErrorText. Both
/// must tell the same story, and the story follows the top-up switch:
/// "top up first" only while the top-up door is open. With it closed the
/// neutral sentence names cash, because no screen can spend a balance.
void main() {
  group('checkoutErrorMessage INSUFFICIENT_WALLET_BALANCE', () {
    for (final locale in const [Locale('en'), Locale('ar')]) {
      final l10n = lookupAppLocalizations(locale);
      final refused = Exception('INSUFFICIENT_WALLET_BALANCE: balance too low');

      test('top-up off answers with the neutral cash sentence ($locale)', () {
        expect(
          checkoutErrorMessage(l10n, refused),
          l10n.checkoutWalletNotAvailable,
        );
        expect(
          checkoutErrorMessage(l10n, refused, walletTopUpEnabled: false),
          l10n.checkoutWalletNotAvailable,
        );
      });

      test('top-up on answers with the top-up sentence ($locale)', () {
        expect(
          checkoutErrorMessage(l10n, refused, walletTopUpEnabled: true),
          l10n.walletPaymentFailed,
        );
      });
    }

    test('WALLET_PAYMENT_NOT_AVAILABLE stays neutral in both branches', () {
      final l10n = lookupAppLocalizations(const Locale('en'));
      final refused = Exception('WALLET_PAYMENT_NOT_AVAILABLE');
      expect(
        checkoutErrorMessage(l10n, refused),
        l10n.checkoutWalletNotAvailable,
      );
      expect(
        checkoutErrorMessage(l10n, refused, walletTopUpEnabled: true),
        l10n.checkoutWalletNotAvailable,
      );
    });
  });
}
