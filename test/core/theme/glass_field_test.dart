import 'package:delwaqty/core/theme/glass_field.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The field is one value: the same tree, the same panel, two fields, and the
/// panel's fill and the background differ only because that value changed.
void main() {
  Future<void> pumpField(WidgetTester tester, GlassFieldData field) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GlassFieldScope(
          data: field,
          child: GlassFieldBackground(
            child: Center(child: GlassCard(child: const Text('x'))),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the panel takes its fill from the field, not from the screen', (
    WidgetTester tester,
  ) async {
    await pumpField(tester, GlassFieldData.deep);
    final GlassCard card = tester.widget<GlassCard>(find.byType(GlassCard));
    expect(
      card.backgroundColor,
      isNull,
      reason: 'the screen must not name a glass colour',
    );
    final BuildContext ctx = tester.element(find.byType(GlassCard));
    expect(GlassFieldData.of(ctx).panelTint, GlassFieldData.deep.panelTint);
  });

  testWidgets('swapping the field changes the field and the panel tint', (
    WidgetTester tester,
  ) async {
    await pumpField(tester, GlassFieldData.deep);
    final BuildContext deepCtx = tester.element(find.byType(GlassCard));
    final GlassFieldData deep = GlassFieldData.of(deepCtx);

    await pumpField(tester, GlassFieldData.softLight);
    final BuildContext softCtx = tester.element(find.byType(GlassCard));
    final GlassFieldData soft = GlassFieldData.of(softCtx);

    expect(deep.kind, GlassFieldKind.deep);
    expect(soft.kind, GlassFieldKind.softLight);
    expect(deep.panelTint, isNot(soft.panelTint));
    expect(deep.contentPrimary, isNot(soft.contentPrimary));
    expect(deep.background, isNot(soft.background));
  });

  testWidgets('with no scope the app falls back to the current field', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext ctx) {
            expect(GlassFieldData.of(ctx), GlassFieldData.current);
            return const SizedBox();
          },
        ),
      ),
    );
  });
}
