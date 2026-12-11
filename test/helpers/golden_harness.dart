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
