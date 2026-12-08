/// Whether a typed amount is one the app may send as money.
///
/// The guard this replaces was `amount == null || amount <= 0` on the client
/// and `IF p_amount IS NULL OR p_amount <= 0` on the server. Both are the same
/// shape and both let a non-finite value through: every comparison with NaN is
/// false, so `double.nan <= 0` is false, and `double.infinity <= 0` is false
/// too. In Postgres `'NaN'::numeric <= 0` is likewise false, so neither side
/// refused it, and the column would have been the first thing to object.
///
/// The refusal belongs where the person types the number, and it belongs to a
/// named problem rather than to whatever exception the value provokes further
/// down. Dart's JSON encoder throws on NaN and Infinity, so before this the
/// path ended in an encoding error, which tells the person nothing about the
/// amount they typed.
///
/// A whole number of piastres is not required here: the amount is a double on
/// its way to a `numeric(10,2)`, and rounding it is [formatMoney]'s and the
/// server's job, not this check's.
library;

import 'package:delwaqty/l10n/app_localizations.dart';

/// Why a typed amount cannot be sent.
enum MoneyInputProblem {
  /// Nothing was typed.
  empty,

  /// Not a number at all: `abc`, `1,5,2`, `١٢abc`.
  notANumber,

  /// NaN, Infinity or -Infinity. A double, but not an amount of money.
  notFinite,

  /// Zero or below.
  notPositive,
}

/// The problem with [raw], or null when it is a usable amount.
///
/// The non-finite check comes before the sign check on purpose: NaN is neither
/// positive nor negative, so a sign test can never be the thing that catches
/// it.
MoneyInputProblem? moneyInputProblem(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) return MoneyInputProblem.empty;
  final double? value = double.tryParse(text);
  if (value == null) return MoneyInputProblem.notANumber;
  if (!value.isFinite) return MoneyInputProblem.notFinite;
  if (value <= 0) return MoneyInputProblem.notPositive;
  return null;
}

/// [raw] as a positive, finite amount, or null when it has a problem.
double? parseMoneyInput(String raw) {
  if (moneyInputProblem(raw) != null) return null;
  return double.parse(raw.trim());
}

/// The sentence to show for [problem].
///
/// Every problem shows the same sentence today. They are separate cases on
/// purpose: a distinct sentence for a non-finite amount is then a one-line
/// change here rather than a re-reading of three guards, and the day someone
/// wants to say "that is not an amount" instead of "enter a valid amount"
/// this is the only place that decides it.
String moneyInputProblemText(AppLocalizations l10n, MoneyInputProblem problem) {
  switch (problem) {
    case MoneyInputProblem.empty:
    case MoneyInputProblem.notANumber:
    case MoneyInputProblem.notFinite:
    case MoneyInputProblem.notPositive:
      return l10n.enterValidAmount;
  }
}
