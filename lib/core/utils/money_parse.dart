/// Parsing a typed money amount, shared by every amount field that sends
/// money to the server.
///
/// One rule for every field, because the fields disagreed and the
/// disagreement collapsed money silently: the merchant payout field
/// replaced the comma with a decimal point before parsing, so a payout
/// typed `1,000` was sent as 1 EGP with no confirmation, while the
/// wallet field refused the same text. A typed amount is either read the
/// way the person typed it or refused with the field's invalid-amount
/// message; it is never reinterpreted into a different amount.
///
/// Accepted shapes, after Arabic-Indic and Persian digits are read as
/// Latin digits, `٬` as a thousands separator and `٫` as a decimal point:
///
/// - plain digits: `100`
/// - a decimal comma or point with one or two digits: `12,25`, `12.5`,
///   `0,50`
/// - thousands groups: `1,000`, `10,000`, `1,000,000`, and with a decimal
///   part `1,000.50` or `1.000,50`
///
/// A single separator followed by exactly three digits is the ambiguous
/// shape: `12,345` can be a thousands group or a three-decimal fraction,
/// and money here has two decimals. It reads as thousands only when the
/// group ends in `0`: `1,200` is 1200, because the fraction reading
/// `1.200` is a two-decimal amount typed with a trailing zero and the
/// separator was typed to group. `12,345` and `1.234` are refused, as
/// are zero (unless [parseMoneyAmount] is told zero is a real amount),
/// negatives, letters, inner spaces, a separator inside a thousands
/// group (`1.0,000.50`) and anything else. Two or more
/// separators in valid groups cannot be a fraction, so `1,234,567`
/// reads as thousands without the trailing-zero condition. A first
/// group starting with `0` is never a valid thousands group in any
/// path: `0,500,000` and `0,500.50` are refused, not read as 500000
/// and 500.50.
///
/// The value is built in piastres with integer arithmetic, so the
/// amount returned is the amount typed, never a binary neighbour of it.
library;

/// The amount [raw] names, or null when it names no amount with at most
/// two decimals. Zero names no amount unless [allowZero] is set, for
/// the fields where zero is a real answer (a deposit of zero, a direct
/// fee of zero) rather than a missing amount.
double? parseMoneyAmount(String raw, {bool allowZero = false}) {
  final text = _normalize(raw.trim());
  if (text.isEmpty) return null;
  for (final c in text.runes) {
    final digit = c >= 0x30 && c <= 0x39;
    if (!digit && c != 0x2C && c != 0x2E) return null;
  }

  final parts = _splitAmount(text);
  if (parts == null) return null;
  final (intDigits, fracDigits) = parts;

  // Every path that builds digits must hand int.parse digits only: a
  // separator left inside a group is a refusal, never a throw. A throw
  // here would crash the build of any field that parses while typing.
  if (!_isDigits(intDigits) ||
      (fracDigits.isNotEmpty && !_isDigits(fracDigits))) {
    return null;
  }

  // Nine significant digits of pounds is beyond every cap the server
  // sets; more is a typing accident, refused rather than rounded.
  final significant = intDigits.replaceFirst(RegExp(r'^0+'), '');
  if (significant.length > 9) return null;
  final pounds = significant.isEmpty ? 0 : int.parse(significant);
  final piastres = pounds * 100 + int.parse(fracDigits.padRight(2, '0'));
  if (piastres == 0 && !allowZero) return null;
  return piastres / 100;
}

/// [amount] with thousands grouped: `1000` renders `1,000` and `1234.5`
/// renders `1,234.50`. For confirmation dialogs, where the person
/// checks the interpreted amount before money moves and the grouping is
/// what makes a missing zero visible. Figures read in passing keep
/// using the ungrouped formatter in money_format.dart.
String formatGroupedMoney(num amount) {
  final fixed = amount.toStringAsFixed(2);
  final dot = fixed.indexOf('.');
  var whole = dot < 0 ? fixed : fixed.substring(0, dot);
  final frac = dot < 0 ? '' : fixed.substring(dot + 1);
  final sign = whole.startsWith('-') ? '-' : '';
  if (sign.isNotEmpty) whole = whole.substring(1);
  final b = StringBuffer(sign);
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
    b.write(whole[i]);
  }
  if (frac != '00') b.write('.$frac');
  return b.toString();
}

/// Arabic-Indic and Persian digits become Latin digits, the Arabic
/// thousands separator `٬` becomes a comma, the Arabic decimal
/// separator `٫` becomes a point, and the Arabic comma `،` becomes a
/// comma. Everything else passes through for the shape checks to judge.
String _normalize(String raw) {
  final b = StringBuffer();
  for (final r in raw.runes) {
    if (r >= 0x660 && r <= 0x669) {
      b.write(r - 0x660);
    } else if (r >= 0x6F0 && r <= 0x6F9) {
      b.write(r - 0x6F0);
    } else if (r == 0x66C || r == 0x60C) {
      b.write(',');
    } else if (r == 0x66B) {
      b.write('.');
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// Splits a normalized amount into its integer digits and its one or two
/// fraction digits ('' when whole), or null when the shape is refused.
(String, String)? _splitAmount(String text) {
  final commas = ','.allMatches(text).length;
  final dots = '.'.allMatches(text).length;

  if (commas > 0 && dots > 0) {
    // The separator that occurs last is the decimal one; the other must
    // group the integer part in thousands.
    final decIndex = text.lastIndexOf(',') > text.lastIndexOf('.')
        ? text.lastIndexOf(',')
        : text.lastIndexOf('.');
    final thouSep = text[decIndex] == ',' ? '.' : ',';
    final intDigits = _thousandsDigits(text.substring(0, decIndex), thouSep);
    final frac = text.substring(decIndex + 1);
    if (intDigits == null || !_isFraction(frac)) return null;
    return (intDigits, frac);
  }

  if (commas == 0 && dots == 0) return (text, '');

  final sep = commas > 0 ? ',' : '.';
  final count = commas > 0 ? commas : dots;
  if (count > 1) {
    final intDigits = _thousandsDigits(text, sep);
    return intDigits == null ? null : (intDigits, '');
  }

  final at = text.indexOf(sep);
  final head = text.substring(0, at);
  final tail = text.substring(at + 1);
  if (_isFraction(tail)) return (head.isEmpty ? '0' : head, tail);
  // The ambiguous shape: one separator, three digits after it. A comma
  // group ending in 0 reads as thousands; a point never does, matching
  // the refusal `1.234` has always had. An empty head, a head longer
  // than a thousands group, or a head starting with 0 is refused
  // either way: `0,500` is a three-decimal fraction, not 500.
  if (sep == ',' &&
      tail.length == 3 &&
      tail.endsWith('0') &&
      head.isNotEmpty &&
      !head.startsWith('0') &&
      head.length <= 3) {
    return (head + tail, '');
  }
  return null;
}

bool _isFraction(String s) => (s.length == 1 || s.length == 2) && _isDigits(s);

bool _isDigits(String s) {
  if (s.isEmpty) return false;
  for (final c in s.runes) {
    if (c < 0x30 || c > 0x39) return false;
  }
  return true;
}

/// The digits of [text] read as thousands groups separated by [sep]:
/// a first group of one to three digits that does not start with 0,
/// then groups of exactly three. Plain digits with no separator are
/// their own group. Null when the grouping is not a thousands
/// grouping.
String? _thousandsDigits(String text, String sep) {
  if (text.isEmpty) return null;
  final groups = text.split(sep);
  if (groups.first.isEmpty || groups.first.length > 3) return null;
  // A thousands grouping never starts with 0: '0,500,000' and
  // '0,500.50' are not amounts anyone typed as thousands, and
  // reading the zero group away would silently scale a
  // fraction-shaped amount x1000. This is the same refusal the
  // ambiguous shape in _splitAmount makes for '0,500' (security
  // HOLD 7679598494 on #1932), applied to every grouping path.
  if (groups.length > 1 && groups.first.startsWith('0')) return null;
  // A group holding the other separator ('1.0' in '1.0,000.50') is not a
  // thousands group: joining it would build '1.0000' and int.parse would
  // throw instead of the amount being refused.
  for (final g in groups) {
    if (!_isDigits(g)) return null;
  }
  for (final g in groups.skip(1)) {
    if (g.length != 3) return null;
  }
  return groups.join();
}
