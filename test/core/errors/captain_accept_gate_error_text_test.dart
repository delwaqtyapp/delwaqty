import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/customer/delivery/data/datasources/remote/supabase_delivery_data_source.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// 833: the captain accept gate refuses with a machine code. The captain must
/// read a sentence that says what to do, never the generic one.
void main() {
  for (final locale in const [Locale('ar'), Locale('en')]) {
    test(
      'accept gate refusals have their own sentence (${locale.languageCode})',
      () {
        final l10n = lookupAppLocalizations(locale);
        final generic = l10n.somethingWentWrong;
        final cases = <String, String>{
          'DRIVER_INELIGIBLE': l10n.captainAcceptIneligible,
          'driver_ineligible': l10n.captainAcceptIneligible,
          'REMITTANCE_OVERDUE': l10n.captainAcceptRemittanceOverdue,
          'WALLET_LOCKED': l10n.captainAcceptWalletLocked,
          'WITHDRAWAL_SUSPENDED': l10n.captainAcceptWithdrawalSuspended,
          'NOT_A_DRIVER': l10n.captainAcceptNotACaptain,
        };
        cases.forEach((code, sentence) {
          final text = appErrorMessage(l10n, DeliveryException(code));
          expect(text, sentence, reason: code);
          expect(text, isNot(generic), reason: code);
        });
        expect(
          {
            l10n.captainAcceptIneligible,
            l10n.captainAcceptRemittanceOverdue,
            l10n.captainAcceptWalletLocked,
            l10n.captainAcceptWithdrawalSuspended,
            l10n.captainAcceptNotACaptain,
          }.length,
          5,
        );
      },
    );
  }
}
