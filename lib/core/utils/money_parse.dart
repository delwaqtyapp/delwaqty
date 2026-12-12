/// Parsing a typed money amount: the one place a person's keystrokes
/// become a number the server will charge on.
///
/// This exists because three money fields each hand-rolled the same
/// `replaceAll(',', '.')` and each inherited the same defect: the comma
/// a person types as a thousands separator became a decimal point, so a
/// merchant withdrawing "1,000" sent a request for 1 pound and nothing
/// on screen said so (defect #3, reproduced live 2026-12-12 with a red
/// test: `1,000` -> 1.0, `2,500` -> 2.5, `10,000` -> 10.0). A silent
/// wrong reading of a typed amount is lost money, so every typed amount
/// in the app parses through [parseMoneyAmount] and nowhere else.
///
/// The reading rules, in order:
///
/// * Arabic-Indic (`٠١٢٣٤٥٦٧٨٩`) and Persian (`۰۱۲۳۴۵۶۷۸۹`) digits read
///   as their Latin digits, the Arabic decimal separator `٫` reads as
///   the decimal point, and the Arabic thousands separator `٬` reads as
///   the grouping comma. A merchant typing on an Arabic keyboard means
///   the same amount.
/// * A dot is always the decimal point: the app prints money with a dot
///   ([formatMoney] in money_format.dart), so the dot a person types
///   back is the one they read.
/// * A comma followed by exactly three digits, in a valid grouping
///   (first group 1-3 digits, every later group exactly 3), is a
///   thousands separator: `1,000` is 1000 and `1,000,000` is 1000000.
///   A comma followed by one or two digits is a decimal comma, the
///   documented habit the payout suite already pins: `12,25` is 12.25.
///   `1,234` therefore reads 1234: as a decimal it would carry three
///   decimals, which money never does, so the grouping is the only
///   money reading the string has.
/// * Anything else is refused, never guessed: mixed or broken groupings
///   (`12,34,56`, `1234,567`), more than two decimals (`1.234`), an
///   empty fraction (`12.`), letters, signs, spaces inside the digits.
///   Refusal returns null and the field shows its invalid-amount error;
///   a refused amount costs a retype, a guessed one costs money.
///
/// The result carries at most two decimals by construction. Zero is a
/// valid reading here (`0.50` is 0.5); whether zero may move is each
/// caller's own rule, and every caller already refuses it.
library;

/// Parses [raw] as a money amount, or returns null when [raw] is not an
/// amount under the rules above.
num? parseMoneyAmount(String raw) {
  final text = _latinDigits(raw.trim());
  if (text.isEmpty) return null;
  for (final unit in text.codeUnits) {
    final isDigit = unit >= 0x30 && unit <= 0x39;
    if (!isDigit && unit != 0x2E && unit != 0x2C && unit != 0x066C) {
      return null;
    }
  }

  final dot = text.indexOf('.');
  if (dot >= 0 && text.indexOf('.', dot + 1) >= 0) return null;
  final wholePart = dot < 0 ? text : text.substring(0, dot);
  final fractionPart = dot < 0 ? null : text.substring(dot + 1);
  if (fractionPart != null &&
      (fractionPart.isEmpty ||
          fractionPart.length > 2 ||
          !_isDigits(fractionPart))) {
    return null;
  }

  final whole = _wholePounds(wholePart, hasDecimalPoint: dot >= 0);
  if (whole == null) return null;
  if (fractionPart == null) return whole;
  return num.parse('$whole.$fractionPart');
}

/// The pounds part of a typed amount: plain digits, or digits grouped
/// by thousands separators. Null when the grouping is not a grouping.
///
/// Without a decimal point, a single Latin comma followed by one or
/// two digits is a decimal comma (`12,25` -> 12.25), so that shape
/// returns the decimal reading instead of whole pounds. The Arabic
/// thousands separator never decimals: it means grouping and only
/// grouping (the Arabic decimal separator is `٫`), so `12٬34` is a
/// broken grouping and is refused, not read as 12.34. With a decimal
/// point present, every separator must group thousands (`1,000.50`).
num? _wholePounds(String part, {required bool hasDecimalPoint}) {
  if (part.isEmpty) return null;
  if (!part.contains(',') && !part.contains(_arabicThousands)) {
    return part.length > 12 ? null : num.parse(part);
  }
  final groups = part.split(RegExp('[,$_arabicThousands]'));
  final decimalComma =
      !hasDecimalPoint &&
      !part.contains(_arabicThousands) &&
      groups.length == 2 &&
      groups[1].isNotEmpty &&
      groups[1].length <= 2;
  if (decimalComma) {
    if (groups[0].isEmpty || groups[0].length > 12) return null;
    return num.parse('${groups[0]}.${groups[1]}');
  }
  if (groups.first.isEmpty || groups.first.length > 3) return null;
  for (final group in groups.skip(1)) {
    if (group.length != 3) return null;
  }
  final digits = groups.join();
  return digits.length > 12 ? null : num.parse(digits);
}

/// True when every character of [text] is a Latin digit. The fraction
/// of a typed amount is digits only: a comma inside it (`1.,5`,
/// `1.5,`) is a refusal, and checking the length alone would hand
/// `num.parse` a string it throws on instead of returning null.
bool _isDigits(String text) {
  for (final unit in text.codeUnits) {
    if (unit < 0x30 || unit > 0x39) return false;
  }
  return text.isNotEmpty;
}

/// The Arabic thousands separator, kept distinct from the Latin comma
/// through parsing: the comma may decimal, this separator may not.
const String _arabicThousands = '٬';

/// [raw] with Arabic-Indic and Persian digits as Latin digits and the
/// Arabic decimal separator as a dot. The Arabic thousands separator
/// stays itself: it groups and only groups, and folding it into the
/// Latin comma would let the decimal-comma rule read `12٬34` as 12.34.
String _latinDigits(String raw) {
  final b = StringBuffer();
  for (final r in raw.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      b.write(r - 0x0660);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.write(r - 0x06F0);
    } else if (r == 0x066B) {
      b.write('.');
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}
