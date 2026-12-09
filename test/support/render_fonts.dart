import 'dart:io';

import 'package:flutter/services.dart';

import 'render_font_paths.dart';

/// Loads every family listed in `render_font_paths.dart`, or throws naming the file that is missing.
///
/// The list lives in its own file because the `Test` job in `.github/workflows/ci.yml` checks the
/// same paths on the runner before any test runs. Two copies of a path list is one indirection away
/// from a green that proves nothing: move a path here and a workflow with its own copy goes green
/// checking a file nothing reads.
Future<void> loadRenderFonts() async {
  for (final entry in renderFontPaths.entries) {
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
