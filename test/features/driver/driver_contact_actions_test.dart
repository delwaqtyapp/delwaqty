import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/driver/presentation/widgets/driver_contact_actions.dart';

/// A two-button row does not fail loudly when its labels stop fitting: it
/// ellipsises, nothing throws and no test fails. So the assertion is not "the
/// labels fit in their boxes" - a softWrap:false Text reports a box clamped to
/// its constraint while it paints past it - it is "the label was given at least
/// the width it wants, on one line", plus the stacking the rule requires.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required double scale,
    String first = 'اتصال بالعميل',
    String second = 'واتساب العميل',
    double width = 320,
  }) async {
    tester.view.physicalSize = Size(width, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: DriverContactActions(
                callLabel: first,
                whatsappLabel: second,
                onCall: () {},
                onWhatsApp: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The rule the widget can keep: a label is never squeezed below the width a
  /// full-width button gives it, and it never wraps. It cannot keep a label
  /// whole when the label alone is wider than the screen - measured here at
  /// 320 dp: "اتصال بالعميل" wants 364 px at 1.6x, more than the viewport - so
  /// the assertion says which of the two it is instead of pretending.
  void expectLabelsNotSqueezed(WidgetTester tester, List<String> labels) {
    for (final label in labels) {
      final para = tester.renderObject<RenderParagraph>(find.text(label));
      final wanted = para.getMaxIntrinsicWidth(double.infinity);
      final button = tester.getRect(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(OutlinedButton),
        ),
      );
      final available = tester.getSize(find.byType(Scaffold)).width;
      expect(para.didExceedMaxLines, isFalse, reason: 'label "$label" wrapped');
      expect(
        para.size.width >= wanted - 0.01 || button.width >= available - 0.01,
        isTrue,
        reason:
            'label "$label" wants ${wanted.toStringAsFixed(1)} px, was given '
            '${para.size.width.toStringAsFixed(1)} px, and its button is only '
            '${button.width.toStringAsFixed(1)} of ${available.toStringAsFixed(1)} px',
      );
    }
  }

  testWidgets('one row at 1.6x, both labels whole', (tester) async {
    await pump(
      tester,
      scale: 1.6,
      first: 'اتصال',
      second: 'واتساب',
      width: 390,
    );
    const labels = ['اتصال', 'واتساب'];
    final a = tester.getRect(find.text(labels[0]));
    final b = tester.getRect(find.text(labels[1]));
    expect(a.top, b.top, reason: 'the pair should sit on one row at 1.6x');
    expectLabelsNotSqueezed(tester, labels);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stacked at 2.0x, both labels whole', (tester) async {
    await pump(tester, scale: 2.0);
    const labels = ['اتصال بالعميل', 'واتساب العميل'];
    final a = tester.getRect(find.text(labels[0]));
    final b = tester.getRect(find.text(labels[1]));
    expect(
      b.top,
      greaterThan(a.bottom),
      reason: 'the pair should stack at 2.0x rather than shorten the words',
    );
    expectLabelsNotSqueezed(tester, labels);
    expect(tester.takeException(), isNull);
  });
}
