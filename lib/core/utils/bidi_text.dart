/// Direction helpers for mixed Arabic/Latin UI text.

/// Wraps text that starts with an LTR character (Latin names, digits) in
/// Unicode directional isolates (LRI/PDI). In an RTL paragraph a bare Latin
/// name makes the truncation ellipsis land on the wrong visual side; the
/// isolate gives the run its own direction so the ellipsis follows the text.
String isolateLtr(String text) {
  if (text.isEmpty) return text;
  final runes = text.runes.toList();
  final first = runes.first;
  final startsLtr =
      (first >= 0x30 && first <= 0x39) || // 0-9
      (first >= 0x41 && first <= 0x5A) || // A-Z
      (first >= 0x61 && first <= 0x7A) || // a-z
      // A signed number (-23%) is an LTR run too: without the isolate the
      // minus is painted after the number in an RTL paragraph (23%-).
      ((first == 0x2D || first == 0x2B) && // - or +
          runes.length > 1 &&
          runes[1] >= 0x30 &&
          runes[1] <= 0x39);
  return startsLtr ? '⁦$text⁩' : text;
}

/// One order item line: quantity, multiplication sign, then the name.
///
/// The sign is `×` (U+00D7), not the Latin letter `x`, and the quantity run
/// is isolated so the number and sign cannot be reordered against an Arabic
/// product name in an RTL paragraph. One formatter for both apps, so the
/// next change to how a quantity reads is made once.
String quantityItemLine(int quantity, String name) =>
    '${isolateLtr('$quantity ×')} $name';
