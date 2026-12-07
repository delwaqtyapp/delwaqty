import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/glass_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Chrome (nav bar, menu, dialog, floating control) takes the field's panel
/// values when a field is in force and keeps its own when none is.
void main() {
  Future<GlassChrome?> chromeUnder(
    WidgetTester tester,
    GlassFieldData field,
  ) async {
    GlassChrome? chrome;
    await tester.pumpWidget(
      MaterialApp(
        theme: field.applyTo(AppTheme.lightTheme()),
        home: GlassFieldScope(
          data: field,
          child: Builder(
            builder: (BuildContext context) {
              chrome = glassChromeOf(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    return chrome;
  }

  testWidgets('no field, no chrome: every caller keeps its own values', (
    WidgetTester tester,
  ) async {
    expect(await chromeUnder(tester, GlassFieldData.flatWhite), isNull);
  });

  testWidgets('the deep field gives chrome the dark panel values', (
    WidgetTester tester,
  ) async {
    final GlassChrome? chrome = await chromeUnder(tester, GlassFieldData.deep);
    expect(chrome, isNotNull);
    expect(chrome!.fill.a, closeTo(0.50, 0.001));
    expect(chrome.blur, 16);
    expect(chrome.border, GlassFieldData.deep.panelBorder);
  });

  testWidgets('the light field gives chrome the measured values', (
    WidgetTester tester,
  ) async {
    final GlassChrome? chrome = await chromeUnder(
      tester,
      GlassFieldData.softLight,
    );
    expect(chrome!.fill.a, closeTo(0.24, 0.001));
    expect(chrome.blur, 20);
    expect(chrome.border, const Color(0x992B1558));
  });
}
