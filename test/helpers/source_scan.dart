// One source scanner for the two font registers under test/.
//
// Both registers decide what a test file does by looking for a token in its
// source, and a token in a comment or inside a string is not a call. Reading the
// raw source is how the golden-font register came to flag a file for naming
// matchesGoldenFile inside a RegExp literal, and how a file that says in its own
// comment that it deliberately has no golden comparison stayed on that register's
// allowlist. A count that passes, or fails, because a regex matched a comment is
// not a count.
//
// So: strip comments and string literals first, then look. What is left is code.

/// [source] with comments removed and every string literal replaced by `""`.
///
/// Handles `//` and `/* */`, single- and double-quoted strings, triple-quoted
/// strings, and raw strings (`r'...'`, `r"..."`), in which a backslash is a
/// literal character and does not escape the closing quote.
///
/// The raw form is not a detail. A raw string ending in a backslash desyncs a
/// scanner that applies the escape rule to it: the closing quote is read as
/// escaped and the scan runs on into the rest of the file, hiding or inventing
/// everything after it. Five files in this tree contain one, all of them
/// `path.replaceAll(r'\', '/')`.
String stripCommentsAndStrings(String source) {
  final out = StringBuffer();
  var i = 0;
  final n = source.length;
  while (i < n) {
    final c = source[i];
    if (c == '/' && i + 1 < n && source[i + 1] == '/') {
      final j = source.indexOf('\n', i);
      i = j < 0 ? n : j;
      continue;
    }
    if (c == '/' && i + 1 < n && source[i + 1] == '*') {
      final j = source.indexOf('*/', i + 2);
      i = j < 0 ? n : j + 2;
      continue;
    }
    var raw = false;
    if ((c == 'r' || c == 'R') &&
        i + 1 < n &&
        (source[i + 1] == "'" || source[i + 1] == '"')) {
      raw = true;
      i++;
    }
    final quote = source[i];
    if (quote == "'" || quote == '"') {
      final triple = source.startsWith(quote * 3, i);
      i += triple ? 3 : 1;
      while (i < n) {
        if (triple) {
          // A backslash escapes the next character inside a non-raw triple
          // string too. Without this, a literal ending in an escaped quote closes
          // early, the stray quote opens a string, and the scan swallows the rest
          // of the file - the same desync as the raw-string case, one shape over.
          if (!raw && source.codeUnitAt(i) == 0x5C) {
            i += 2;
            continue;
          }
          if (source.startsWith(quote * 3, i)) {
            i += 3;
            break;
          }
        } else {
          // A backslash escapes the next character, unless the string is raw.
          // Compared by code unit so this file holds no raw string of a lone
          // backslash, which is what made an earlier stripper read its own
          // closing quote as escaped.
          if (!raw && source.codeUnitAt(i) == 0x5C) {
            i += 2;
            continue;
          }
          if (source[i] == quote) {
            i++;
            break;
          }
        }
        i++;
      }
      out.write('""');
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}
