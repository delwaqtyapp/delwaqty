/// Money formatting for every figure a person reads.
///
/// The server keeps money in `numeric(10,2)` and charges the piastres, so a
/// figure on screen has to carry them. A hand-rolled `toStringAsFixed(0)`
/// drops the fraction without a word: a cart that charges 33.40 reads "33",
/// and the customer pays more than he read. Screens call [formatMoney] instead
/// of formatting money themselves.
///
/// Display only. Never send the result back to the server as a value.
library;

/// Decimals each currency renders. EGP is pounds and piastres, so two.
const Map<String, int> moneyDecimalsByCurrency = {'EGP': 2};

/// What a currency this file has not learned yet renders.
const int _fallbackMoneyDecimals = 2;

/// [amount] with the currency's decimals: `32.5` becomes `32.50`.
///
/// [currency] is an ISO code, matched without case. A null amount renders as
/// [whenNull] (empty by default), never as a zero nobody measured, and so does
/// a non-finite one: "Infinity" is not money.
String formatMoney(
  num? amount, {
  String currency = 'EGP',
  String whenNull = '',
}) {
  if (amount == null) return whenNull;
  final double value = amount.toDouble();
  if (!value.isFinite) return whenNull;
  final int decimals =
      moneyDecimalsByCurrency[currency.toUpperCase()] ?? _fallbackMoneyDecimals;
  // A negative zero is a rounding artefact, not a figure anyone reads.
  if (value == 0) return 0.0.toStringAsFixed(decimals);
  return value.toStringAsFixed(decimals);
}
