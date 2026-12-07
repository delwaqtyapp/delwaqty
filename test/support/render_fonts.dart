import 'dart:io';

import 'package:flutter/services.dart';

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
  }
}
