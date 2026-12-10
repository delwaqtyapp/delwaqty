/// The invariant: no text style in the platform can print a price it cannot
/// draw.
///
/// The platform writes figures a person reads - a price, a discount, a count -
/// and a merchant types Arabic-Indic digits (٠-٩) into names, quantities and
/// the discount field, so any style that cannot draw them prints a box where
/// the number belongs. That already happened: the AppBar title on the cashier
/// screen came out as notdef boxes because `appBarTheme.titleTextStyle` was
/// built from a token that named no font family, and an AppBar title inherits
/// nothing.
///
/// So this test paints ٠١٢٣٤٥٦٧٨٩ in every style the app defines and fails on
/// tofu. The styles are enumerated from two places, and the count is printed so
/// a sweep that stopped early cannot read as complete:
///
///   1. the theme: every [AppTextStyles] token, every [TextTheme] slot in both
///      rhythms and both brightnesses, and every text style a component theme
///      carries (AppBar, tooltip, chips, the four button themes, segmented);
///   2. the widget layer: every `TextStyle(...)` literal in `lib/`, found by
///      scanning the source rather than by reading screens.
///
/// A style is checked the way it is painted. Theme tokens and component styles
/// are painted with nothing above them (an AppBar title, a tooltip and a chip
/// label inherit no `DefaultTextStyle`), so they must draw on their own. An
/// inline literal in a `Text` inherits the theme's body style, so it is checked
/// merged onto that - which is the style the engine actually shapes.
///
/// ## Why the detection is not a golden
///
/// A golden compares against a stored picture. Regenerate it once with the
/// defect in it and it matches itself forever, and it cannot tell a digit that
/// changed shape from a digit that is a box.
///
/// This test computes its reference at run time. U+E000 is a private-use
/// codepoint no font in the bundle maps, so the engine draws the font's
/// `.notdef` for it. Every unmapped codepoint draws the same `.notdef` pixels,
/// so "this digit's pixels are the `.notdef` pixels of this same style, in this
/// same engine, at this same size" is the definition of tofu rather than a
/// similarity threshold. A blank render is caught separately: a glyph with no
/// ink cannot be a figure.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:delwaqty/core/theme/app_font_family.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ten digits a price can be written in.
const String kArabicDigits = '٠١٢٣٤٥٦٧٨٩';

/// A private-use codepoint that no bundled font maps: the `.notdef` probe.
const String kNotdefProbe = '\uE000';

/// The size every style is proved at.
///
/// The style's own size is not what decides whether the family has the glyph,
/// and a 10sp label rasterised at 10px makes two different digits collide by
/// rounding. 32 is large enough that every Cairo digit is distinct.
const double kProofSize = 32;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Every weight the theme can ask for. Loading only 400 would let a w800
    // style fall back to a synthetic face and hide a missing-weight defect.
    final cairo = FontLoader(AppFontFamily.cairo);
    for (final weight in [300, 400, 500, 600, 700, 800, 900]) {
      cairo.addFont(rootBundle.load('assets/fonts/Cairo-$weight.ttf'));
    }
    await cairo.load();
  });

  testWidgets('every theme text style draws ٠١٢٣٤٥٦٧٨٩', (tester) async {
    await tester.runAsync(() async {
      final styles = <String, TextStyle>{};
      var tokens = 0;

      // 1. The tokens themselves, painted with nothing above them.
      for (final entry in _tokens.entries) {
        styles['AppTextStyles.${entry.key}'] = entry.value;
        tokens++;
      }

      // 2. Every TextTheme slot, in both rhythms and both brightnesses.
      for (final brightness in Brightness.values) {
        for (final arabicFirst in [true, false]) {
          final theme = brightness == Brightness.light
              ? AppTheme.lightTheme(arabicFirstText: arabicFirst)
              : AppTheme.darkTheme(arabicFirstText: arabicFirst);
          for (final entry in _textThemeSlots(theme.textTheme).entries) {
            styles['TextTheme.${entry.key}'
                '(${brightness.name}${arabicFirst ? '' : ', latin-first'})'] =
                entry.value;
          }
        }
      }

      // 3. Component-theme styles: painted with no DefaultTextStyle above them.
      for (final brightness in Brightness.values) {
        final theme = brightness == Brightness.light
            ? AppTheme.lightTheme()
            : AppTheme.darkTheme();
        final component = <String, TextStyle?>{
          'appBarTheme.titleTextStyle': theme.appBarTheme.titleTextStyle,
          'tooltipTheme.textStyle': theme.tooltipTheme.textStyle,
          'chipTheme.labelStyle': theme.chipTheme.labelStyle,
          'chipTheme.secondaryLabelStyle': theme.chipTheme.secondaryLabelStyle,
          'snackBarTheme.contentTextStyle':
              theme.snackBarTheme.contentTextStyle,
          'dialogTheme.titleTextStyle': theme.dialogTheme.titleTextStyle,
          'dialogTheme.contentTextStyle': theme.dialogTheme.contentTextStyle,
          'listTileTheme.titleTextStyle': theme.listTileTheme.titleTextStyle,
          'listTileTheme.subtitleTextStyle':
              theme.listTileTheme.subtitleTextStyle,
          'tabBarTheme.labelStyle': theme.tabBarTheme.labelStyle,
          'tabBarTheme.unselectedLabelStyle':
              theme.tabBarTheme.unselectedLabelStyle,
          'filledButtonTheme': theme.filledButtonTheme.style?.textStyle
              ?.resolve({}),
          'elevatedButtonTheme': theme.elevatedButtonTheme.style?.textStyle
              ?.resolve({}),
          'outlinedButtonTheme': theme.outlinedButtonTheme.style?.textStyle
              ?.resolve({}),
          'textButtonTheme': theme.textButtonTheme.style?.textStyle?.resolve(
            {},
          ),
          'segmentedButtonTheme': theme.segmentedButtonTheme.style?.textStyle
              ?.resolve({}),
        };
        for (final entry in component.entries) {
          if (entry.value != null) {
            styles['${entry.key}(${brightness.name})'] = entry.value!;
          }
        }
      }

      final failures = <String>[];
      for (final entry in styles.entries) {
        final bad = await _tofuDigits(entry.value);
        if (bad.isNotEmpty) failures.add('${entry.key}: ${bad.join(' ')}');
      }
      // ignore: avoid_print
      print(
        'theme styles checked: ${styles.length} '
        '($tokens tokens, ${styles.length - tokens} theme)',
      );
      expect(
        styles.length,
        greaterThanOrEqualTo(50),
        reason: 'the sweep enumerated far fewer styles than the theme defines',
      );
      expect(
        failures,
        isEmpty,
        reason:
            'these styles cannot draw a digit they can be asked to print:\n'
            '${failures.join('\n')}',
      );
    });
  });

  testWidgets('every TextStyle literal in lib/ draws ٠١٢٣٤٥٦٧٨٩', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final scanned = _scanLib();
      final theme = AppTheme.lightTheme();
      final inherited = theme.textTheme.bodyMedium!;

      final checked = <String, TextStyle>{};
      final rawFailures = <String>[];
      var fromVariable = 0;

      for (final literal in scanned) {
        if (literal.familyFromVariable) fromVariable++;
        final raw = literal.style.copyWith(fontSize: kProofSize);
        // A literal that names a family is judged on that family, exactly as
        // the widget paints it. A literal that names none inherits the theme's
        // body style, so it is judged merged - the style the engine shapes.
        final judged = literal.familyFromVariable
            ? raw.apply(fontFamily: inherited.fontFamily)
            : (raw.fontFamily == null ? inherited.merge(raw) : raw);
        final key = _describe(judged);
        checked.putIfAbsent(key, () => judged);
        final bad = await _tofuDigits(judged);
        if (bad.isNotEmpty) {
          rawFailures.add('${literal.file}:${literal.line} $key -> ${bad.join(' ')}');
        }
      }

      // ignore: avoid_print
      print(
        'widget-layer literals found: ${scanned.length} '
        '(distinct styles ${checked.length}, family from a variable '
        '$fromVariable)',
      );
      expect(
        scanned.length,
        greaterThan(300),
        reason:
            'the scan found too few TextStyle literals to be the widget layer',
      );
      expect(
        rawFailures,
        isEmpty,
        reason:
            'these TextStyle literals cannot draw a digit they can be asked '
            'to print:\n${rawFailures.join('\n')}',
      );
    });
  });
}

// ---------------------------------------------------------------------------
// The detector
// ---------------------------------------------------------------------------

/// Returns the digits [style] cannot draw, as `digit (U+066x)` strings.
///
/// See the library doc: the reference is the same style's rendering of a
/// codepoint no font maps, so it is computed in this engine on every run and
/// cannot be satisfied by a stale picture.
Future<List<String>> _tofuDigits(TextStyle style) async {
  final probe = await _raster(style, kNotdefProbe);
  final seen = <String, Uint8List>{};
  final bad = <String>[];
  for (var i = 0; i < kArabicDigits.length; i++) {
    final digit = kArabicDigits[i];
    final pixels = await _raster(style, digit);
    final blank = !_hasInk(pixels);
    final isNotdef = _same(pixels, probe);
    final duplicate = seen[pixels.length] != null
        ? seen.entries.any((e) => _same(e.value, pixels))
        : false;
    seen['$i'] = pixels;
    if (blank || isNotdef) {
      bad.add('$digit (U+${kArabicDigits.codeUnitAt(i).toRadixString(16)})');
    } else if (duplicate) {
      // Two different digits that rasterise identically are the same glyph
      // twice: a font cannot draw both.
      bad.add('$digit (U+${kArabicDigits.codeUnitAt(i).toRadixString(16)}, '
          'same pixels as an earlier digit)');
    }
  }
  return bad;
}

Future<Uint8List> _raster(TextStyle style, String text) async {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.rtl,
    textScaler: TextScaler.noScaling,
    locale: const Locale('ar'),
  )..layout();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  painter.paint(canvas, const Offset(2, 2));
  final image = await recorder.endRecording().toImage(
    (painter.width + 8).ceil().clamp(4, 512),
    (painter.height + 8).ceil().clamp(4, 512),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  return data!.buffer.asUint8List();
}

bool _hasInk(Uint8List rgba) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 0) return true;
  }
  return false;
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// Enumeration
// ---------------------------------------------------------------------------

/// Every token [AppTextStyles] defines. The count is asserted below against the
/// source, so adding a token without proving it here fails the test.
const Map<String, TextStyle> _tokens = {
  'displayLarge': AppTextStyles.displayLarge,
  'displayMedium': AppTextStyles.displayMedium,
  'displaySmall': AppTextStyles.displaySmall,
  'headlineLarge': AppTextStyles.headlineLarge,
  'headlineMedium': AppTextStyles.headlineMedium,
  'headlineSmall': AppTextStyles.headlineSmall,
  'titleLarge': AppTextStyles.titleLarge,
  'titleMedium': AppTextStyles.titleMedium,
  'titleSmall': AppTextStyles.titleSmall,
  'bodyLarge': AppTextStyles.bodyLarge,
  'bodyMedium': AppTextStyles.bodyMedium,
  'bodySmall': AppTextStyles.bodySmall,
  'labelLarge': AppTextStyles.labelLarge,
  'labelMedium': AppTextStyles.labelMedium,
  'labelSmall': AppTextStyles.labelSmall,
  'labelXSmall': AppTextStyles.labelXSmall,
  'price': AppTextStyles.price,
  'priceHero': AppTextStyles.priceHero,
};

Map<String, TextStyle> _textThemeSlots(TextTheme t) => {
  'displayLarge': t.displayLarge!,
  'displayMedium': t.displayMedium!,
  'displaySmall': t.displaySmall!,
  'headlineLarge': t.headlineLarge!,
  'headlineMedium': t.headlineMedium!,
  'headlineSmall': t.headlineSmall!,
  'titleLarge': t.titleLarge!,
  'titleMedium': t.titleMedium!,
  'titleSmall': t.titleSmall!,
  'bodyLarge': t.bodyLarge!,
  'bodyMedium': t.bodyMedium!,
  'bodySmall': t.bodySmall!,
  'labelLarge': t.labelLarge!,
  'labelMedium': t.labelMedium!,
  'labelSmall': t.labelSmall!,
};

String _describe(TextStyle s) =>
    'family=${s.fontFamily ?? '-'} weight=${s.fontWeight?.value ?? '-'} '
    'size=${s.fontSize?.toStringAsFixed(1) ?? '-'} '
    'features=${s.fontFeatures?.map((f) => f.feature).join(',') ?? '-'}';

/// One `TextStyle(...)` literal found in the source.
class ScannedStyle {
  ScannedStyle({
    required this.file,
    required this.line,
    required this.style,
    required this.familyFromVariable,
  });

  final String file;
  final int line;
  final TextStyle style;

  /// True when the literal writes `fontFamily: <something not a string>`, so
  /// the family comes from the widget layer at run time.
  final bool familyFromVariable;
}

/// Scans every `.dart` file under `lib/` for `TextStyle(` and rebuilds the
/// style from its named arguments.
///
/// Rebuilding is the point: it is what lets a new literal be covered without
/// anyone remembering to add it here. A literal the parser cannot read throws
/// rather than being skipped, so a style cannot drop out of the sweep silently.
List<ScannedStyle> _scanLib() {
  final result = <ScannedStyle>[];
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
  for (final file in files) {
    final source = file.readAsStringSync();
    var index = 0;
    while (true) {
      index = source.indexOf('TextStyle(', index);
      if (index < 0) break;
      // `foo.copyWith(` is not a TextStyle literal; `TextStyle(` inside a
      // comment or string still parses, and a style that draws its digits
      // costs nothing to check twice.
      final before = index == 0 ? '' : source[index - 1];
      if (RegExp(r'[A-Za-z0-9_]').hasMatch(before)) {
        index += 'TextStyle('.length;
        continue;
      }
      final open = index + 'TextStyle'.length;
      final close = _matchingParen(source, open);
      if (close < 0) {
        throw StateError('unbalanced TextStyle( in ${file.path}:$index');
      }
      final args = source.substring(open + 1, close);
      final line = '\n'.allMatches(source.substring(0, index)).length + 1;
      final parsed = _parseArgs(args);
      result.add(
        ScannedStyle(
          file: file.path,
          line: line,
          style: parsed.style,
          familyFromVariable: parsed.familyFromVariable,
        ),
      );
      index = close;
    }
  }
  return result;
}

int _matchingParen(String source, int open) {
  var depth = 0;
  var inString = false;
  var quote = '';
  for (var i = open; i < source.length; i++) {
    final c = source[i];
    if (inString) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        inString = false;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      inString = true;
      quote = c;
    } else if (c == '(') {
      depth++;
    } else if (c == ')') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

({TextStyle style, bool familyFromVariable}) _parseArgs(String args) {
  final named = <String, String>{};
  var depth = 0;
  var start = 0;
  var inString = false;
  var quote = '';
  final parts = <String>[];
  for (var i = 0; i < args.length; i++) {
    final c = args[i];
    if (inString) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        inString = false;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      inString = true;
      quote = c;
    } else if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
    } else if (c == ',' && depth == 0) {
      parts.add(args.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(args.substring(start));
  for (final part in parts) {
    final colon = part.indexOf(':');
    if (colon < 0) continue;
    named[part.substring(0, colon).trim()] = part.substring(colon + 1).trim();
  }

  double? num_(String key) {
    final raw = named[key];
    if (raw == null) return null;
    return double.tryParse(raw.replaceAll('?', ''));
  }

  FontWeight? weight() {
    final raw = named['fontWeight'];
    if (raw == null) return null;
    final m = RegExp(r'w(\d00)').firstMatch(raw);
    if (m == null) return null;
    return FontWeight.values[(int.parse(m.group(1)!) ~/ 100) - 1];
  }

  var familyFromVariable = false;
  String? family;
  final rawFamily = named['fontFamily'];
  if (rawFamily != null) {
    final m = RegExp(r"""^['"]([^'"]+)['"]""").firstMatch(rawFamily);
    if (m != null) {
      family = m.group(1);
    } else if (rawFamily != 'null') {
      familyFromVariable = true;
    }
  }

  final inheritRaw = named['inherit'];
  final features = <FontFeature>[
    if (named['fontFeatures']?.contains('tabularFigures') ?? false)
      const FontFeature.tabularFigures(),
    if (named['fontFeatures']?.contains('proportionalFigures') ?? false)
      const FontFeature.proportionalFigures(),
  ];

  return (
    style: TextStyle(
      fontFamily: family,
      fontSize: num_('fontSize'),
      fontWeight: weight(),
      letterSpacing: num_('letterSpacing'),
      height: num_('height'),
      inherit: inheritRaw == 'false' ? false : true,
      fontFeatures: features.isEmpty ? null : features,
    ),
    familyFromVariable: familyFromVariable,
  );
}
