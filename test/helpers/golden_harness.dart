// Golden tests: the committed PNG is the evidence, so where it came from is part
// of the test.
//
// Every image under a goldens/ directory must come from the goldens-<sha>
// artifact of a "Golden regenerate" dispatch at the commit that carries it,
// rendered with the Flutter version in .flutter-version and the fonts in fonts/.
// See docs/FLUTTER_RENDER_HARNESS.md, "Where a committed golden comes from", and
// the rule in CONTRIBUTING.md.
//
// What nothing here checks: that a committed PNG is the artifact's bytes. The
// comparison asks whether the file equals what today's pinned renderer draws,
// not who made it, so an image rendered elsewhere or edited by hand is invisible
// to it. A reviewer looking at the picture is the only thing that closes that.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared setup for widget golden tests.
///
/// Font weights are passed explicitly per test on purpose: the engine font
/// collection is shared inside one test process, so loading extra weights
/// can change font resolution in unrelated golden tests. Keep each test's
/// weights exactly as before when migrating (no pixel changes).
Future<void> loadGoldenFonts({
  List<int> cairoWeights = const [400],
  bool materialIcons = false,
}) async {
  final cairo = FontLoader('Cairo');
  for (final w in cairoWeights) {
    cairo.addFont(rootBundle.load('fonts/Cairo-$w.ttf'));
  }
  await cairo.load();
  if (materialIcons) {
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  }
}

/// Fixed logical viewport at devicePixelRatio 1, reset on teardown.
void setGoldenViewport(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double devicePixelRatio = 1,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = devicePixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Drain the engine's 'fonts_change' message after a font load.
///
/// Registering a font makes the engine send a system message that every live paragraph answers by
/// scheduling a relayout frame. It arrives on the real event loop rather than in the test's fake
/// async zone, so a test that loads fonts and then finishes can leave that callback pending: the
/// scheduler then reports "an animation is still running even after the widget tree was disposed"
/// and the failure names a test whose assertions all passed. This gives the message a turn to
/// arrive and a frame to consume it.
Future<void> drainSystemFontsChange(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

/// Fails when any text in the tree is laid out in a font this run never
/// loaded.
///
/// The engine's fallback font in a test is Ahem, which draws every glyph as a
/// box. A golden taken over that frame pins a picture of a broken screen as if
/// it were the screen, and it passes for as long as nothing else in the
/// process happens to supply the missing family - which is why this is an
/// assertion and not something a reviewer is expected to notice.
///
/// Pass exactly the families the harness registered (usually 'Cairo',
/// 'NotoSansCyrillic' and 'MaterialIcons'). A style with no family at all is a
/// failure too: it resolves to the test default, which is the box font.
void expectEveryGlyphHasALoadedFont(
  WidgetTester tester, {
  required Set<String> loadedFamilies,
}) {
  final unbacked = <String>{};
  for (final element in find.byType(RichText).evaluate()) {
    final rich = element.widget as RichText;
    final family = rich.text.style?.fontFamily;
    if (family == null || !loadedFamilies.contains(family)) {
      unbacked.add('${family ?? '<no family>'} :: ${rich.text.toPlainText()}');
    }
  }
  expect(
    unbacked,
    isEmpty,
    reason:
        'these runs are laid out in a font this test never loaded, so they '
        'render as boxes and the golden would pin a broken frame: $unbacked',
  );
}

/// Fails when any rendered [EditableText] has no explicit font family.
///
/// A non-null family is the contract here; this guard deliberately does not
/// decide which named families the caller registered. RichText glyph coverage
/// remains the separate job of [expectEveryGlyphHasALoadedFont].
void expectEditableTextHasFontFamily(
  WidgetTester tester, {
  bool requireEditableText = false,
}) {
  final editableTexts = find
      .byType(EditableText)
      .evaluate()
      .map((element) => element.widget as EditableText)
      .toList();
  if (requireEditableText) {
    expect(
      editableTexts,
      isNotEmpty,
      reason: 'this check must run on a screen with an editable text field',
    );
  }

  final missing = <String>[
    for (var index = 0; index < editableTexts.length; index++)
      if (editableTexts[index].style.fontFamily == null) 'EditableText #$index',
  ];
  expect(
    missing,
    isEmpty,
    reason: 'EditableText styles without a font family: $missing',
  );
}

/// Checks editable-field families before pinning a golden image.
Future<void> expectGoldenMatches(
  WidgetTester tester,
  Finder finder,
  String goldenPath, {
  Set<String>? loadedFamilies,
  bool requireEditableText = false,
}) async {
  if (loadedFamilies != null) {
    expectEveryGlyphHasALoadedFont(tester, loadedFamilies: loadedFamilies);
  }
  expectEditableTextHasFontFamily(
    tester,
    requireEditableText: requireEditableText,
  );
  await expectLater(finder, matchesGoldenFile(goldenPath));
}
