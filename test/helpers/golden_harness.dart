import 'package:flutter/rendering.dart';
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
    cairo.addFont(rootBundle.load('assets/fonts/Cairo-$w.ttf'));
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

/// Proves a single line of text is not being clipped by the box around it.
///
/// Read this before writing the next "the label fits" assertion.
///
/// Box geometry cannot prove text is not clipped. A [Text] whose paragraph is
/// clamped by its parent (any `softWrap: false` / `maxLines: 1` label, or a
/// label inside a fixed-size box) reports a size clamped to the constraints it
/// was given while it PAINTS past them. So a label's rect sitting inside the
/// box's rect is satisfied by a clipped label: the boxes agree, the pixels do
/// not.
///
/// This is not a theory. The add-photo tile on the merchant product form was
/// sized to a square cell; at a 2x text scale its Arabic label was wider than
/// the cell and painted outside the tile's border. A test asserting the label's
/// rect was inside the tile's rect passed with the defect still in place, and
/// it was only caught by reverting the fix and watching the test fail. See
/// test/features/provider/merchant/product_images_editor_test.dart.
///
/// What proves it: the paragraph's laid-out width against the width the text
/// wants. Limits: for text that is allowed to wrap, the proof is
/// `didExceedMaxLines` being false where lines are capped, or a golden that
/// shows the pixels; test/shared/widgets/readable_fit_text_test.dart counts
/// laid-out baselines for that case.
void expectTextNotClipped(
  WidgetTester tester,
  Finder finder, {
  String? reason,
}) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final wanted = paragraph.getMaxIntrinsicWidth(double.infinity);
  expect(
    paragraph.size.width,
    closeTo(wanted, 0.5),
    reason:
        reason ??
        'the text is clamped by its parent, so it paints outside the box '
            'that claims to hold it',
  );
}

/// Proves a label that is allowed to wrap is not being truncated either.
///
/// The companion to [expectTextNotClipped] for text capped at more than one
/// line with `overflow: TextOverflow.ellipsis`. There the proof is not width
/// against intrinsic width - a wrapped line legitimately differs - but whether
/// the paragraph ran out of lines. `didExceedMaxLines` is true only when the
/// text was cut, so a false here means every character was painted.
void expectTextNotTruncated(
  WidgetTester tester,
  Finder finder, {
  String? reason,
}) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  expect(
    paragraph.didExceedMaxLines,
    isFalse,
    reason:
        reason ??
        'the text was cut at its line cap, so part of it is not painted',
  );
}
