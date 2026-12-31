// A proof that pumps a widget and then asserts a measurement is measuring the
// fonts it loaded, and loadGoldenFonts leaves materialIcons at false. So a proof
// can load Cairo, draw every icon as a missing-glyph box whose width is not the
// glyph's, and measure a layout the app never produces - which is how a
// scrollbar proof came to assert a 55.86dp overflow that existed only because
// the text font was a placeholder, and how a banner was measured 6dp past an
// edge it does not cross.
//
// A layout proof here is a test file that pumps a widget and asserts geometry or
// pixels. It complies when it calls loadGoldenFonts with materialIcons: true,
// which is also its statement of which fonts it loaded.
//
// This list is a debt register, not a permission slip, in the shape of
// test/golden_font_allowlist_test.dart: a file may be on it, a file may not be
// off it while it still offends, and a file may not stay on it after it stops.
//
// Regenerate after a deliberate change with:
//   LAYOUT_FONTS_ALLOWLIST_WRITE=1 flutter test test/layout_proof_fonts_test.dart
// which prints the current offenders and writes nothing; paste them into
// test/layout_proof_fonts_allowlist.txt and say in the PR why the count moved.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _allowlistPath = 'test/layout_proof_fonts_allowlist.txt';

/// The source with comments and string literals removed, so a word in prose or
/// in a constant cannot be read as a call. This is the trap the register exists
/// to name, one level up: a count that passes because a regex matched a comment
/// is not a count.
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
    if (c == "'" || c == '"') {
      final quote = c;
      i++;
      while (i < n) {
        // A backslash escapes the next character. Compared by code unit so the
        // scanner's own source holds no raw string of a lone backslash, which
        // is what made this stripper read its closing quote as escaped.
        if (source.codeUnitAt(i) == 0x5C) {
          i += 2;
          continue;
        }
        if (source[i] == quote) {
          i++;
          break;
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

final _renders = RegExp(r'pumpWidget');
final _measures = RegExp(
  r'didExceedMaxLines|getRect\(|getSize\(|getTopLeft\(|getBottomRight\('
  r'|getCenter\(|RenderFlex|overflow|toByteData\(|toImage\(',
);
final _pins = RegExp(r'matchesGoldenFile');
final _fontCall = RegExp(r'loadGoldenFonts\s*\((.*?)\)', dotAll: true);

/// Every .dart file under test/ that pumps a widget, asserts geometry or pixels,
/// and does not load the shipped font set.
List<String> layoutProofFontOffenders() {
  final offenders = <String>[];
  for (final entity in Directory('test').listSync(recursive: true)) {
    if (entity is! File) continue;
    final path = entity.path.replaceAll(r'\', '/');
    if (!path.endsWith('_test.dart')) continue;
    final source = stripCommentsAndStrings(entity.readAsStringSync());
    if (!_renders.hasMatch(source)) continue;
    if (!_measures.hasMatch(source) && !_pins.hasMatch(source)) continue;
    final calls = _fontCall.allMatches(source).map((m) => m.group(1) ?? '');
    if (calls.any((c) => c.contains('materialIcons: true'))) continue;
    offenders.add(path);
  }
  offenders.sort();
  return offenders;
}

List<String> readAllowlist() {
  final file = File(_allowlistPath);
  if (!file.existsSync()) return <String>[];
  return file
      .readAsLinesSync()
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .toList()
    ..sort();
}

void main() {
  test('every layout proof loads the shipped fonts, or is on the allowlist', () {
    final offenders = layoutProofFontOffenders();
    final allowed = readAllowlist().toSet();

    final unlisted = offenders.where((f) => !allowed.contains(f)).toList();
    expect(
      unlisted,
      isEmpty,
      reason:
          'these proofs measure a layout with a font set the app does not '
          'ship - loadGoldenFonts with materialIcons: true, or add the file to '
          '$_allowlistPath with the reason in the PR: $unlisted',
    );
  });

  test('the allowlist names no file that no longer offends', () {
    final offenders = layoutProofFontOffenders().toSet();
    final stale = readAllowlist().where((f) => !offenders.contains(f)).toList();
    expect(
      stale,
      isEmpty,
      reason:
          'these files are on $_allowlistPath and no longer offend, so the '
          'register is out of date and the count in the PR no longer means '
          'anything: $stale',
    );
  });

  test('the allowlist is regenerable from this test', () {
    if (Platform.environment['LAYOUT_FONTS_ALLOWLIST_WRITE'] != '1') return;
    final offenders = layoutProofFontOffenders();
    // ignore: avoid_print
    print(offenders.join('\n'));
  });
}
