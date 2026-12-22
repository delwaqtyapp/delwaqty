import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Keep the driver's amount and currency in the same localized form on every
/// page, card, and completion message.
String formatDriverMoney(
  AppLocalizations l10n,
  num amount, {
  required String currency,
}) {
  final label = currency == 'EGP' ? l10n.egp : currency;
  return l10n.amountWithCurrency(formatMoney(amount), label);
}
