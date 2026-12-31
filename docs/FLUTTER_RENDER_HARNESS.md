# Rendering a Flutter screen to a PNG without a device

A screenshot of a real screen, at a real width and a real text scale, with no
emulator, no Chrome, and no web build. This is how the admin roles matrix was
looked at on a 320dp phone at 2x text before it merged.

The mechanism is Flutter's own golden-file support: a widget test pumps the real
page into a real render tree, and `matchesGoldenFile` writes the rendered pixels
to a PNG. `--update-goldens` writes the file instead of comparing against it.

## What you need

- A Flutter SDK (this was written against 3.50.1, stable) at `/tmp/flutter`.
- The repo with dependencies fetched (`flutter pub get`, or the test command does
  it for you).
- Three fonts:
  - `/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf` (Latin)
  - `/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf` (Arabic)
  - `/tmp/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf`
    (every `Icon`)

Without the font step every glyph renders as a filled box and the screenshot
tells you nothing about wrapping. With it, Arabic shapes and joins properly.

MaterialIcons is the one that gets forgotten, and it fails silently: the picture
still renders, the golden still passes, and every icon comes out as an empty box
that reads like a widget bug. That is what happened to the admin panel renders on
7 Dec, where a visibility icon was read as a stray checkbox next to a switch.
`test/support/render_fonts.dart` loads all three and throws naming the file if
one is missing, so call that instead of copying a font list into each harness.

## The harness

One throwaway file under `test/`. It is **not** committed: a golden test with no
committed golden image fails CI, and a committed golden image fails CI on every
font or layout change for no benefit.

```dart
import 'package:delwaqty/.../the_page.dart';      // the page under test
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/render_fonts.dart';                // Latin, Arabic, MaterialIcons

void main() {
  setUpAll(() async {
    await loadRenderFonts();
  });

  testWidgets('the screen at 320dp, 2x text, Arabic', (tester) async {
    // Size and text scale are set on the test view, not with a MediaQuery
    // wrapper: MaterialApp inserts its own MediaQuery from the view and would
    // discard a wrapper placed outside it.
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;           // 1 physical px = 1 logical dp
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        // Every provider the page watches has to answer without a server.
        overrides: [
          someFutureProvider.overrideWith((ref) async => <whatever the page needs>),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),           // 'en' for the English pass
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['NotoArabic'],  // Arabic falls through here
          ),
          home: const Scaffold(body: ThePage()),
        ),
      ),
    );

    // Two pumps, not pumpAndSettle: a CircularProgressIndicator animates
    // forever, so pumpAndSettle times out while the provider futures resolve.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/tmp/the_page_ar_320_x2.png'),
    );
  });
}
```

Run it:

```bash
TZ=UTC /tmp/flutter/bin/flutter test --update-goldens test/tmp_the_page_render_test.dart
```

`TZ=UTC` is not decoration: committed goldens come from the UTC render, and CI
runs the suite under `TZ=UTC`. A frame regenerated in another zone is written
straight into the tree and then fails in CI for ever, for a reason no change
caused. Only the frames that print a relative time are affected - the two in
the remittance extension golden test - but there is no way to know which of
those a render touches, so the command is always UTC.

The PNG lands next to the test, at `test/goldens/tmp/…`. Open it, or read it
back with the file reader, and look at it.

## Making the picture useful

- **One image per question.** A phone viewport (`Size(320, 640)`) answers "what
  does a person see when the screen opens". A tall one (`Size(320, 3000)`) shows
  the whole page in one image so you can read every row. Take both.
- **Both text scales.** 1x is the default; 2x is the accessibility setting that
  breaks fixed-width layouts, and it is the one that found the defect in the
  matrix table.
- **Both languages.** Arabic is the one the owner and the admins actually read,
  and right-to-left wrapping fails differently from English.
- **Overflow is silent in a table.** A `Table` does not throw when a cell's text
  is wider than its column; it wraps or clips. The screenshot is the only check.
  A `RenderFlex` overflow, by contrast, fails the test with an exception, so a
  passing test does not mean the layout is good, only that nothing overflowed a
  Flex.

## What this does not prove

It is the real widget tree, real text layout and real fonts, but it is not the
app: no platform channels, no real data, no device density, no system font
scaling curve, no keyboard. It answers "does this layout hold up at this width
and this text scale", which is the question that keeps getting answered "render
owed".

## Where a committed golden comes from

Every PNG under `test/**/goldens/` came from a `golden-regenerate` run at the
commit that carries it, rendered with the Flutter version in `.flutter-version`
and the fonts in `fonts/`, and committed from that run's `goldens-<sha>`
artifact. That is the only provenance this repository accepts:

1. dispatch `Golden regenerate` with `ref` = the full 40-character sha of the
   head that will carry the image, and `path` = the test file or directory;
2. the run prints the Flutter version and the sha256 of the Cairo fonts it
   rendered with into its step summary, so the image can be traced to a
   renderer;
3. download the `goldens-<sha>` artifact and commit those bytes unmodified.

A run that changes no PNG fails on purpose: "regenerated nothing" means either
the path names no golden test or the images already matched, and neither is
something to review.

### The hole, stated plainly

Nothing here checks that a committed PNG is the artifact's bytes. The comparison
asks whether the bytes on disk equal what today's pinned renderer draws; it
cannot ask who produced them or with which SDK. A golden committed from a
sandbox therefore passes as soon as that sandbox happens to agree with CI, and
the record of which toolchain made the image is lost at exactly the moment it
matters, which is a future SDK bump where the question is whether a picture
changed because the renderer changed.

Provenance here is a record, not a control. A reviewer looking at the image is
what closes the gap, and that is also why the workflow never commits: a machine
that commits its own output turns any bug into the expected picture.
