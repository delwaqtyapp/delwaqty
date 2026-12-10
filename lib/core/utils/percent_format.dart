/// Percentage formatting for every figure a person reads.
///
/// A percent sign is not punctuation that can be concatenated onto a number. The
/// Arabic symbol carries bidi marks on both sides (intl's `ar` symbol is
/// `\u200E%\u200E`), and a hand-built `'$value%'` drops them, so the sign sits
/// wherever the bidi algorithm decides: inside a right-to-left paragraph that is
/// the wrong side of the digits, and the figure reads as if the sign belonged to
/// the word beside it. Composing through [NumberFormat.percentPattern] keeps the
/// sign on the side the locale puts it on and gives English the plain `25%` for
/// free, because the pattern is asked for per locale rather than assumed.
///
/// Digits stay Latin in both languages, for the same reason money does: that is
/// what the tills in this market print. See money_format.dart.
///
/// Display only. Never send the result back to the server as a value.
library;

import 'package:intl/intl.dart';

/// [fraction] as a percentage in [locale]: `0.25` is `25%` in English, and the
/// same figure with the Arabic symbol and its bidi marks in Arabic.
///
/// A null or non-finite value renders as [whenNull], never as a zero nobody
/// measured, and never as `NaN`.
String formatPercent(
  num? fraction, {
  String locale = 'en',
  String whenNull = '',
}) {
  if (fraction == null) return whenNull;
  final double value = fraction.toDouble();
  if (!value.isFinite) return whenNull;
  return NumberFormat.percentPattern(locale).format(value);
}
