import 'package:delwaqty/features/provider/merchant/data/pos_customers_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Turns a customer/debt failure into a sentence the shop can act on.
///
/// 'Not authorized' is the server's own words for the owner gate on
/// `pos_customers_list` (929), and it is the one refusal worth naming: a staff
/// account that reaches this screen should be told it is the owner's screen,
/// not shown an empty list that looks like a shop with no customers.
/// [saving] picks the wording: a customer that failed to save must not be
/// reported as a list that failed to load, because the shop's next move is
/// different (fix the entry, not retry the screen).
String posCustomerErrorText(
  AppLocalizations l10n,
  Object error, {
  bool saving = false,
}) {
  final generic = saving
      ? l10n.posCustomerErrorSave
      : l10n.posCustomerErrorGeneric;
  if (error is PosCustomerException) {
    return switch (error.code) {
      'NO_MERCHANT' => l10n.posCustomerErrorNoShop,
      _ => generic,
    };
  }
  if (error is PostgrestException) {
    if (error.message.contains('Not authorized')) {
      return l10n.posCustomerErrorForbidden;
    }
    return generic;
  }
  return generic;
}

/// The ledger kind, in the shop's words.
String posDebtKindLabel(AppLocalizations l10n, String kind) => switch (kind) {
  'charge' => l10n.posDebtCharge,
  'payment' => l10n.posDebtPayment,
  'reversal' => l10n.posDebtReversal,
  _ => kind,
};
