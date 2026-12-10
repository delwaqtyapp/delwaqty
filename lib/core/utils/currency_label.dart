/// The unit beside an amount, as a person reads it.
///
/// An amount's unit is read, not parsed. `EGP` is a token an Egyptian customer
/// or captain has to translate, and on the offer sheet it sat under the fare on
/// the screen where a captain decides whether to accept a job. In Arabic the
/// word is جنيه, and the ISO code appears nowhere a customer or a captain reads
/// it.
///
/// The code is kept where an amount has to be unambiguous against a record
/// rather than read: the admin transaction ledger and the admin pricing rows
/// still print `EGP` on purpose, and they do it by passing the code through
/// themselves rather than by calling this.
///
/// A currency this app has no word for falls back to its own code, because a
/// code someone can look up beats a blank beside an amount.
library;

import 'package:delwaqty/l10n/app_localizations.dart';

/// [code] as the localized currency word, never as the ISO code for the app's
/// own currency.
///
/// `localizedCurrency(l10n, 'EGP')` is the Arabic word for the pound, and the
/// same call with a null or empty code answers the same thing: a screen showing
/// money with no currency on the row is showing this app's money.
String localizedCurrency(AppLocalizations l10n, String? code) {
  final String normalised = (code ?? '').trim().toUpperCase();
  if (normalised.isEmpty || normalised == 'EGP') return l10n.currencySymbol;
  return normalised;
}
