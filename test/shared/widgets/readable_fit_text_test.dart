import 'package:delwaqty/shared/widgets/readable_fit_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../support/shipped_currency_unit.dart';

/// Counts the lines the paragraph actually laid out, by taking the boxes the
/// selection covers and counting the distinct baselines they start on. A
/// height threshold would be a proxy; this is the line count itself.
int _renderedLines(WidgetTester tester, String text) {
  final Finder paragraph = find
      .descendant(
        of: find.byType(ReadableFitText),
        matching: find.byType(RichText),
      )
      .first;
  final RenderParagraph render = tester.renderObject<RenderParagraph>(
    paragraph,
  );
  final boxes = render.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  return boxes.map((box) => box.top.roundToDouble()).toSet().length;
}

Widget _host(Widget child) => MaterialApp(
  theme: ThemeData(useMaterial3: true),
  home: Scaffold(
    body: Center(child: SizedBox(width: 100, child: child)),
  ),
);

void main() {
  setUpAll(() async {
    await loadGoldenFonts();
  });

  testWidgets('atomic money shrinks instead of breaking across lines', (
    WidgetTester tester,
  ) async {
    setGoldenViewport(tester, size: const Size(320, 400));
    await tester.pumpWidget(
      _host(
        const ReadableFitText(
          '12345.75 $shippedArabicCurrencyUnit',
          atomic: true,
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // The failure this guards: the figure fitted by flowing onto a second
    // line, so "12345.75 جنيه" painted as "12345." over "75 جنيه" and no
    // overflow was reported because nothing overflowed.
    expect(
      _renderedLines(tester, '12345.75 $shippedArabicCurrencyUnit'),
      1,
      reason: 'a money string must render on exactly one line',
    );
    expect(find.byType(FittedBox), findsOneWidget);
  });

  testWidgets('text that is not money still wraps when it cannot shrink', (
    WidgetTester tester,
  ) async {
    setGoldenViewport(tester, size: const Size(320, 400));
    await tester.pumpWidget(
      _host(
        const ReadableFitText(
          '12345.75 $shippedArabicCurrencyUnit',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Without atomic this is the behaviour that produced the dashboard
    // defect, kept here so the difference between the two is pinned.
    expect(
      _renderedLines(tester, '12345.75 $shippedArabicCurrencyUnit'),
      greaterThan(1),
    );
  });
}
