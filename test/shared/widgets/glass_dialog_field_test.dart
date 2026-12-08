import 'dart:ui';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/glass_field.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The dialog is glass already; what it must not do is keep a fill of its own
/// once a field is in force, or lose the one it has when no field is.
void main() {
  Future<void> pump(WidgetTester tester, GlassFieldData field) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: field.applyTo(AppTheme.lightTheme()),
        home: GlassFieldScope(
          data: field,
          child: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: GlassDialog(
                  content: const Text('c'),
                  actions: <Widget>[
                    TextButton(onPressed: () {}, child: const Text('ok')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Color fillOf(WidgetTester tester) {
    final Finder inDialog = find.descendant(
      of: find.byType(GlassDialog),
      matching: find.byType(Material),
    );
    final Material m = tester
        .widgetList<Material>(inDialog)
        .firstWhere((Material m) => m.color != null && m.color!.a > 0.01);
    return m.color!;
  }

  String blurOf(WidgetTester tester) {
    final BackdropFilter f = tester.widget<BackdropFilter>(
      find
          .descendant(
            of: find.byType(GlassDialog),
            matching: find.byType(BackdropFilter),
          )
          .first,
    );
    return f.filter.toString();
  }

  testWidgets('with no field the dialog keeps its own fill and blur', (
    WidgetTester tester,
  ) async {
    await pump(tester, GlassFieldData.flatWhite);
    expect(fillOf(tester).a, closeTo(0.55, 0.001));
    expect(blurOf(tester), contains('28.0'));
  });

  testWidgets('on a field the dialog is the same glass as the cards', (
    WidgetTester tester,
  ) async {
    await pump(tester, GlassFieldData.deep);
    expect(fillOf(tester).a, closeTo(GlassFieldData.deep.panelAlpha, 0.001));
    expect(blurOf(tester), contains('16.0'));
    final Iterable<DecoratedBox> boxes = tester.widgetList<DecoratedBox>(
      find.byType(DecoratedBox),
    );
    final bool hasFieldHairline = boxes
        .map((DecoratedBox b) => b.decoration)
        .whereType<BoxDecoration>()
        .any(
          (BoxDecoration d) =>
              d.border != null &&
              (d.border! as Border).top.color ==
                  GlassFieldData.deep.panelBorder,
        );
    expect(hasFieldHairline, isTrue);
  });

  testWidgets('the light field brings its own hairline into the dialog', (
    WidgetTester tester,
  ) async {
    await pump(tester, GlassFieldData.softLight);
    expect(
      fillOf(tester).a,
      closeTo(GlassFieldData.softLight.panelAlpha, 0.001),
    );
    expect(blurOf(tester), contains('20.0'));
  });
}
