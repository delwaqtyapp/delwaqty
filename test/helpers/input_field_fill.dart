import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Two probes for the same question: does this text field paint the theme's
/// field fill, in this mode?
///
/// They exist because a local `fillColor:` on an InputDecoration is legal Dart
/// that overrides the theme silently, and two admin pages carried
/// `fillColor: Colors.white` for a year. On a white page that reads as a design;
/// on the dark member list it is a bright pill. Asserting the widget's own
/// arguments cannot catch it - the arguments are exactly where the wrong colour
/// lives - so the probes look at what the field resolves to and what it paints.
///
/// [expectResolvedFillIsThemeToken] is the mechanism: the InputDecorator's
/// decoration after TextField has merged the theme, which is what the field
/// actually draws with. It is the only one of the two that can see the defect in
/// light mode, where a white fill and the token composited over white differ by
/// less than a visible amount.
///
/// [expectPaintedFillIsTokenOverSurface] is the outcome: one pixel inside the
/// painted field against one pixel of the surface beside it, alpha-blended with
/// the token. It is what catches a fill that arrives some other way, such as a
/// coloured container behind a transparent field, and it is the probe that says
/// out loud that a dark-mode field must not be near-white.
///
/// Both take a [Finder] so a page with more than one field can name its own; the
/// default is the page's only TextField.

InputDecoration resolvedDecoration(WidgetTester tester, {Finder? field}) {
  final target = field ?? find.byType(TextField);
  expect(target, findsOneWidget, reason: 'the field under test');
  final decorator = find.descendant(
    of: target,
    matching: find.byType(InputDecorator),
  );
  return tester.widget<InputDecorator>(decorator).decoration;
}

void expectResolvedFillIsThemeToken(
  WidgetTester tester, {
  required bool dark,
  Finder? field,
}) {
  final theme = Theme.of(tester.element(field ?? find.byType(TextField)));
  final token = theme.inputDecorationTheme.fillColor;
  expect(token, isNotNull, reason: 'the theme must say what a field is');
  expect(token, isNot(Colors.white), reason: 'dark=$dark');

  final decoration = resolvedDecoration(tester, field: field);
  expect(
    decoration.fillColor,
    token,
    reason:
        'the field must paint the theme token, not a colour of its own - a '
        'local fill is how the white pill got in (dark=$dark)',
  );
  expect(decoration.filled, isTrue, reason: 'dark=$dark');
  expect(
    decoration.border,
    theme.inputDecorationTheme.border,
    reason: 'the border comes from the theme too (dark=$dark)',
  );
  expect(
    decoration.enabledBorder,
    theme.inputDecorationTheme.enabledBorder,
    reason: 'the enabled border comes from the theme too (dark=$dark)',
  );
}

/// Reads the frame under [captureKey] and compares a pixel of the field with
/// the token composited over a pixel of the surface beside it.
Future<void> expectPaintedFillIsTokenOverSurface(
  WidgetTester tester, {
  required bool dark,
  required Key captureKey,
  Finder? field,
}) async {
  final theme = Theme.of(tester.element(field ?? find.byType(TextField)));
  final token = theme.inputDecorationTheme.fillColor!;
  final rect = tester.getRect(field ?? find.byType(TextField));

  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(captureKey),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
  // Inside the field past the text and clear of the prefix icon; and the same
  // row just outside its edge, which is what the field sits on.
  final inside = await tester.runAsync(
    () => _paintedPixel(image!, Offset(rect.right - 28, rect.center.dy)),
  );
  final beside = await tester.runAsync(
    () => _paintedPixel(image!, Offset(rect.right + 5, rect.center.dy)),
  );
  image!.dispose();

  final expected = Color.alphaBlend(token, beside!);
  for (final (name, got, want) in [
    ('red', inside!.r, expected.r),
    ('green', inside.g, expected.g),
    ('blue', inside.b, expected.b),
  ]) {
    expect(
      (got - want).abs(),
      lessThan(0.04),
      reason:
          'the painted field is not the theme token over its own surface '
          '($name: got $got, want $want; beside=$beside inside=$inside, '
          'dark=$dark)',
    );
  }
  if (dark) {
    expect(
      inside.computeLuminance(),
      lessThan(0.5),
      reason: 'a white field on a dark page (dark=$dark)',
    );
  }
}

Future<Color> _paintedPixel(ui.Image image, Offset at) async {
  final data = await image.toByteData();
  const ratio = 2;
  final x = (at.dx * ratio).round().clamp(0, image.width - 1);
  final y = (at.dy * ratio).round().clamp(0, image.height - 1);
  final i = (y * image.width + x) * 4;
  return Color.fromARGB(
    data!.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
}
