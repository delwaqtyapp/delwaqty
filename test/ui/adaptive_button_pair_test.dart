import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/shared/widgets/adaptive_button_pair.dart';

/// A pair of buttons does not fail loudly when its labels stop fitting: each
/// label ellipsises, nothing throws, no test fails, and the app ships a button
/// that reads "واتسا...". These tests pin the rule that replaced that: side by
/// side while both labels fit, stacked when they do not, and the label is
/// never shortened.
void main() {
  Future<void> pumpPair(
    WidgetTester tester, {
    required double textScale,
    required String first,
    required String second,
  }) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: AdaptiveButtonPair(
                first: OutlinedButton(onPressed: () {}, child: Text(first)),
                second: OutlinedButton(onPressed: () {}, child: Text(second)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('short labels stay side by side at 1x', (tester) async {
    await pumpPair(tester, textScale: 1.0, first: 'Call', second: 'Chat');
    final a = tester.getRect(find.text('Call'));
    final b = tester.getRect(find.text('Chat'));
    expect(a.top, b.top);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long labels stack at 2x instead of ellipsising', (tester) async {
    await pumpPair(
      tester,
      textScale: 2.0,
      first: 'اتصال بالعميل',
      second: 'واتساب العميل',
    );
    final a = tester.getRect(find.text('اتصال بالعميل'));
    final b = tester.getRect(find.text('واتساب العميل'));
    expect(b.top, greaterThan(a.bottom));
    expect(tester.takeException(), isNull);
  });
}
