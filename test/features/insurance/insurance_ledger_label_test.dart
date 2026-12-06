import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/insurance/presentation/widgets/insurance_wallet_view.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

void main() {
  final en = AppLocalizationsEn();
  final ar = AppLocalizationsAr();

  group('insuranceLedgerTitle', () {
    test('a refund the customer has not received says owed', () {
      expect(
        insuranceLedgerTitle(en, {
          'kind': 'refund_payout',
          'payment_state': 'owed',
        }),
        en.insRefundOwed,
      );
      expect(
        insuranceLedgerTitle(ar, {
          'kind': 'refund_payout',
          'payment_state': 'owed',
        }),
        ar.insRefundOwed,
      );
      expect(en.insRefundOwed, isNot(en.insRefundPaid));
    });

    test('a refund handed over in cash says paid', () {
      expect(
        insuranceLedgerTitle(en, {
          'kind': 'refund_payout',
          'payment_state': 'paid',
        }),
        en.insRefundPaid,
      );
    });

    test('an older server, a withdrawn obligation or an unknown state assert nothing', () {
      for (final state in [null, 'withdrawn', 'something_new']) {
        expect(
          insuranceLedgerTitle(en, {
            'kind': 'refund_payout',
            'payment_state': state,
          }),
          en.insRefundToACustomer,
        );
      }
      expect(
        insuranceLedgerTitle(en, {'kind': 'refund_payout'}),
        en.insRefundToACustomer,
      );
    });

    test('every other kind keeps its own label', () {
      expect(insuranceLedgerTitle(en, {'kind': 'topup'}), en.insTopUp);
      expect(insuranceLedgerTitle(en, {'kind': 'withdraw'}), en.insWithdrawal);
      expect(
        insuranceLedgerTitle(en, {'kind': 'guarantee_payout'}),
        en.insGuaranteePaidToTheMerchant,
      );
    });
  });
}
