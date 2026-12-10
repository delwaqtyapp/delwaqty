import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The fonts a render harness has to load before it can produce a picture worth
/// looking at.
///
/// MaterialIcons is the one that gets forgotten, and forgetting it fails
/// silently: every icon in the picture renders as an empty box, the golden still
/// matches, and the picture looks like a widget bug rather than a missing font.
/// That is exactly what happened to the admin panel renders on 7 Dec, where a
/// visibility icon read as a stray checkbox next to a switch.
///
/// Every path is checked, so a moved font fails loudly instead of quietly
/// changing what the picture shows.
const _fonts = <String, List<String>>{
  'Roboto': ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'],
  'NotoArabic': ['/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf'],
  'MaterialIcons': [
    '/tmp/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ],
};

/// The families this harness has actually loaded, in this test file's process.
///
/// A harness that loads fonts by name and a theme that asks for a family by
/// name can silently disagree, and the failure mode is not an error: the text
/// renders in a fallback face with different metrics and every measurement
/// comes back plausible and wrong. That is how a store page was reported as
/// overflowing at four sizes on 9 Dec when the page, measured in the face it
/// is actually themed with, does not overflow at all.
final Set<String> _loadedFamilies = <String>{};

/// The Cairo faces the app ships, loaded from the asset bundle.
///
/// Use this in any harness that renders a page themed with
/// `AppTheme.lightTheme(fontFamily: 'Cairo')`. `loadRenderFonts` alone does not
/// load Cairo, and a page themed for Cairo rendered without it silently falls
/// back.
Future<void> loadCairoFonts() async {
  const weights = <String>['400', '500', '600', '700', '800', '900'];
  final loader = FontLoader('Cairo');
  for (final weight in weights) {
    loader.addFont(rootBundle.load('assets/fonts/Cairo-$weight.ttf'));
  }
  await loader.load();
  _loadedFamilies.add('Cairo');
}

/// Fails the test when [family] was never loaded, naming it.
///
/// Call this with the family the theme asks for before measuring or capturing
/// anything. A missing face has to be a red test, not a wider string.
void requireLoadedFamily(String family) {
  if (_loadedFamilies.contains(family) || _fonts.containsKey(family)) return;
  throw StateError(
    'render fonts: the theme asks for "$family" but this harness never loaded '
    'it, so every width measured here belongs to a fallback face. Load it '
    'with loadCairoFonts() (or the matching loader) before measuring.',
  );
}

/// Loads every family above, or throws naming the file that is missing.
Future<void> loadRenderFonts() async {
  for (final entry in _fonts.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final file = File(path);
      if (!file.existsSync()) {
        throw StateError(
          'render fonts: ${entry.key} is missing $path. '
          'Without it the picture renders placeholder glyphs and still passes.',
        );
      }
      loader.addFont(
        Future.value(
          ByteData.view(Uint8List.fromList(file.readAsBytesSync()).buffer),
        ),
      );
    }
    await loader.load();
    _loadedFamilies.add(entry.key);
  }
}
