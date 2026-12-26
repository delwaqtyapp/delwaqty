/// Whether a typed amount is one the app may send as money.
///
/// Top-up fields accept the localized shapes handled by [parseMoneyAmount],
/// including comma decimals, thousands groups and Arabic-Indic digits. The
/// non-finite check comes first so NaN and infinities keep their own reason.
library;

import 'package:delwaqty/core/utils/money_parse.dart';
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
  if (value != null && !value.isFinite) return MoneyInputProblem.notFinite;
  if (value != null && value <= 0) return MoneyInputProblem.notPositive;
  final double? parsed = parseMoneyAmount(text, allowZero: true);
  if (parsed == null) return MoneyInputProblem.notANumber;
  if (parsed <= 0) return MoneyInputProblem.notPositive;
  return null;
}

/// [raw] as a positive, finite amount, or null when it has a problem.
double? parseMoneyInput(String raw) {
  if (moneyInputProblem(raw) != null) return null;
  return parseMoneyAmount(raw);
}

/// The problem to flag inline when an amount field loses focus, or null
/// when nothing should be flagged yet.
///
/// An empty field flags nothing on blur: the person may be on their way
/// to a preset amount or another field, and submit still refuses empty
/// with its own message. A non-empty amount that cannot be sent - `12.`
/// with the fraction never typed, `0`, a refused grouping - is flagged
/// where it was typed, on leaving the field, instead of reading at
/// submit exactly like an empty field does.
MoneyInputProblem? moneyInputBlurProblem(String raw) {
  if (raw.trim().isEmpty) return null;
  return moneyInputProblem(raw);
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
