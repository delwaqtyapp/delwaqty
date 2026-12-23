/// Money formatting for every figure a person reads.
///
/// The server keeps money in `numeric(10,2)` and charges the piastres, so a
/// figure on screen has to carry them. A hand-rolled `toStringAsFixed(0)`
/// drops the fraction without a word: a cart that charges 33.40 reads "33",
/// and the customer pays more than he read. Screens call [formatMoney] instead
/// of formatting money themselves.
///
/// A whole amount prints as a whole number, with no decimal point and no
/// trailing zeros: `12.00` is `12`. An amount with any fraction prints at the
/// currency's full decimals, never one and never trimmed: `1.50` is `1.50`,
/// not `1.5`, and `1.005` is `1.01`. The rule is per amount, and it is the
/// merchant's own: a cashier printing 12 instead of 12.00 is what he asked for,
/// and a figure showing one decimal reads as a different number from the one
/// beside it.
///
/// Digits are Latin (`0`-`9`) in both languages, because that is what the
/// cashier systems in this market print. Nothing here converts them; a
/// merchant who wants Arabic-Indic numerals switches that on for his own
/// receipts, and that setting lives above this function rather than inside it.
///
/// The two shapes coexist on one receipt on purpose. Padding a whole amount to
/// `25.00` teaches the eye to skip the decimals, and then the one figure that
/// has a fraction is the one nobody reads. Mixed precision is the point, not a
/// defect: do not unify it.
///
/// Display only. Never send the result back to the server as a value.
///
/// Halves round away from zero: `1.005` renders `1.01`. `toStringAsFixed`
/// rounds the binary value underneath the number, and the double nearest 1.005
/// is a hair under it, so it renders `1.00`; a figure half a piastre short
/// reads one piastre under what the server charges, which is the shape of the
/// total-changed dialog (#1054). So the rounding here is done on the decimal
/// the number prints as, not on the binary under it.
///
/// Thousands are not grouped: `1234567` renders `1234567.00`. The one grouped
/// money formatter in the app is `financeMoney` in the admin finance tables,
/// where columns of large figures are scanned rather than read one at a time.
/// Grouping here would lengthen every customer figure by a character per
/// thousand on screens measured at 320dp, so it is a separate change with its
/// own before/after rather than a difference two formatters keep by accident.
library;

/// How many decimals a currency has: EGP is pounds and piastres, so two.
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
  if (value == 0) return '0';
  return _wholeAmountsPrintWhole(_fixedHalfAwayFromZero(value, decimals));
}

/// Drops a fractional part that rounded to nothing: `12.00` becomes `12`, and
/// `12.50` is left alone. Only trailing zeros go, so `1.50` never becomes
/// `1.5` and `1.01` never becomes `1.0`.
String _wholeAmountsPrintWhole(String text) {
  final int dot = text.indexOf('.');
  if (dot < 0) return text;
  final String fraction = text.substring(dot + 1);
  if (fraction.isEmpty) return text.substring(0, dot);
  for (final String digit in fraction.split('')) {
    if (digit != '0') return text;
  }
  return text.substring(0, dot);
}

/// [amount] rounded to its currency's decimals: `32.5` becomes `32.5`, and
/// `1.005` becomes `1.01`. The same rule as [formatMoney], applied to the
/// value instead of the text.
///
/// Money arithmetic that has to agree with the server uses this. The server
/// rounds `numeric` with `round(x, 2)`, which is exact; `(x * 100).round()`
/// multiplies the binary double first, and `1.005 * 100` is
/// `100.49999999999999`, so that form rounds 1.005 down to 1.00 where the
/// server rounds it up to 1.01. A figure the app computes and the server
/// charges must not differ by a piastre, because that is what raises the
/// total-changed dialog.
///
/// A non-finite amount comes back unchanged: there is no piastre to round
/// it to.
double roundMoney(num amount, {String currency = 'EGP'}) {
  final String text = formatMoney(amount, currency: currency);
  return text.isEmpty ? amount.toDouble() : double.parse(text);
}

/// [value] at [decimals] places, halves away from zero, rounded on the decimal
/// the number prints as rather than on the binary under it.
String _fixedHalfAwayFromZero(double value, int decimals) {
  final String text = value.toString();
  if (text.contains('e') || text.contains('E')) {
    // Beyond the range money lives in. The platform's own rounding is the
    // honest answer there rather than a number invented here.
    return value.toStringAsFixed(decimals);
  }
  final bool negative = text.startsWith('-');
  final String unsigned = negative ? text.substring(1) : text;
  final int dot = unsigned.indexOf('.');
  final String whole = dot < 0 ? unsigned : unsigned.substring(0, dot);
  final String fraction = dot < 0 ? '' : unsigned.substring(dot + 1);
  final String kept = fraction.padRight(decimals, '0').substring(0, decimals);
  final String dropped = fraction.length > decimals
      ? fraction.substring(decimals)
      : '';
  var digits = BigInt.parse(whole + kept);
  if (dropped.isNotEmpty &&
      dropped.compareTo('5'.padRight(dropped.length, '0')) >= 0) {
    digits += BigInt.one;
  }
  final String padded = digits.toString().padLeft(whole.length + decimals, '0');
  final String pounds = padded.substring(0, padded.length - decimals);
  final String piastres = padded.substring(padded.length - decimals);
  final String sign = negative && digits != BigInt.zero ? '-' : '';
  return decimals == 0 ? '$sign$pounds' : '$sign$pounds.$piastres';
}

/// Inserts thousands separators into the whole part of a formatted figure.
///
/// "152300.50" is a number a person has to count digits to read; "152,300.50"
/// is one they can compare at a glance. On a money screen in an admin panel the
/// whole job is spotting a figure that looks wrong, so the separators are part
/// of the figure rather than decoration. The fraction is left exactly as it is.
String groupThousands(String formatted) {
  final dot = formatted.indexOf('.');
  final whole = dot == -1 ? formatted : formatted.substring(0, dot);
  final rest = dot == -1 ? '' : formatted.substring(dot);
  final negative = whole.startsWith('-');
  final digits = negative ? whole.substring(1) : whole;
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return '${negative ? '-' : ''}$buffer$rest';
}
