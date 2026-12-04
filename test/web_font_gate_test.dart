import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// T5 / W-008: merchant-card and category icons rendered as tofu boxes for
// seconds after every navigation/reload, then resolved. Root cause, verified
// against the built web output: (1) the Cairo preloads pointed at
// assets/fonts/Cairo-*.ttf, which 404s — pubspec fonts ship at
// assets/assets/fonts/ in the build; (2) a preload only warms the HTTP
// cache, it never puts the font in document.fonts, so the engine painted
// before its own FontFace resolved. The fix loads the fonts via FontFace
// and gates engine boot on them (fail-open timeout).
void main() {
  group('T5/W-008 web font gate', () {
    late String html;

    setUpAll(() {
      html = File('web/index.html').readAsStringSync();
    });

    test('Cairo preloads use the real built-web path (assets/assets/fonts)',
        () {
      // FontManifest.json records the asset key "assets/fonts/…", resolved
      // against the assets/ base, so the built file lives at
      // assets/assets/fonts/Cairo-*.ttf. The old href warmed nothing.
      for (final weight in ['400', '500', '600', '700']) {
        expect(
          html,
          contains(
            '<link rel="preload" href="assets/assets/fonts/Cairo-$weight.ttf" as="font" type="font/ttf" crossorigin>',
          ),
          reason: 'Cairo-$weight preload must point at assets/assets/fonts/',
        );
      }
    });

    test('no Cairo preload uses the 404 path assets/fonts/Cairo-', () {
      expect(
        html,
        isNot(contains('href="assets/fonts/Cairo-')),
        reason: 'assets/fonts/Cairo-*.ttf does not exist in the built web output',
      );
    });

    test('MaterialIcons preload uses its real path', () {
      expect(
        html,
        contains(
          '<link rel="preload" href="assets/fonts/MaterialIcons-Regular.otf" as="font" type="font/otf" crossorigin>',
        ),
      );
    });

    test('MaterialIcons faceFor family is the engine family MaterialIcons (no space)',
        () {
      // flutter_tools kMaterialFonts / FontManifest.json / IconData.fontFamily
      // all use 'MaterialIcons' (no space). CSS family matching is literal:
      // 'Material Icons' would land the FontFace under a family nothing in
      // the app requests, so the icon font would be cache-warmed, not gated.
      expect(html, contains("family: 'MaterialIcons'"));
      expect(html, isNot(contains("family: 'Material Icons'")));
    });

    test('engine boot waits on the font gate before first paint', () {
      expect(html, contains('__delwaqtyFontsReady'));
      expect(html, contains('onEntrypointLoaded'));
      expect(html, contains('new FontFace'));
      expect(html, contains('initializeEngine'));
      expect(html, contains('runApp'));
    });

    test('font gate fails open so a missing font never blocks boot', () {
      expect(html, contains('TIMEOUT_MS'));
      expect(html, contains('Promise.race'));
    });

    test('no flutter_bootstrap.js script tag remains (inline bootstrap)',
        () {
      // The HTML comment still names flutter_bootstrap.js (it explains the
      // replacement), so assert on the script tag, not the bare string.
      expect(html, isNot(contains('<script src="flutter_bootstrap.js"')));
    });
  });
}
