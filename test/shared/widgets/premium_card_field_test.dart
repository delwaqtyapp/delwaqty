import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/glass_field.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// PremiumCard is the card 32 pages sit on. On a glass field it stops painting
/// its own surface; on the flat white field it paints exactly what it paints
/// today, and an explicit colour from a page still wins on both.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    GlassFieldData? field,
    Color? color,
  }) async {
    final GlassFieldData f = field ?? GlassFieldData.flatWhite;
    await tester.pumpWidget(
      MaterialApp(
        theme: f.applyTo(AppTheme.lightTheme()),
        home: GlassFieldScope(
          data: f,
          child: Scaffold(
            body: Center(
              child: PremiumCard(color: color, child: const Text('p')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  BoxDecoration panel(WidgetTester tester) {
    final Iterable<Container> containers = tester.widgetList<Container>(
      find.byType(Container),
    );
    final Container c = containers.firstWhere((Container c) {
      final Decoration? d = c.decoration;
      return d is BoxDecoration && d.color != null && d.borderRadius != null;
    });
    return c.decoration! as BoxDecoration;
  }

  testWidgets('on the flat white field the card paints today\'s surface', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    final BoxDecoration d = panel(tester);
    expect(d.color, AppTheme.lightTheme().colorScheme.surfaceContainerLowest);
    expect(d.color!.a, 1.0);
    expect(d.border, isNull);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('on the deep field the card becomes a 0.4 panel behind a blur', (
    WidgetTester tester,
  ) async {
    await pump(tester, field: GlassFieldData.deep);
    final BoxDecoration d = panel(tester);
    expect(d.color!.a, closeTo(GlassFieldData.deep.panelAlpha, 0.001));
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect((d.border! as Border).top.color, GlassFieldData.deep.panelBorder);
  });

  testWidgets('a page that passes its own colour keeps it on a glass field', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      field: GlassFieldData.deep,
      color: const Color(0xFF123456),
    );
    final BoxDecoration d = panel(tester);
    expect(d.color, const Color(0xFF123456));
    // No blur for a card that is deliberately opaque.
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('a gradient card is left alone on a glass field', (
    WidgetTester tester,
  ) async {
    final GlassFieldData f = GlassFieldData.deep;
    await tester.pumpWidget(
      MaterialApp(
        theme: f.applyTo(AppTheme.lightTheme()),
        home: GlassFieldScope(
          data: f,
          child: const Scaffold(
            body: Center(
              child: PremiumCard(
                gradient: LinearGradient(
                  colors: <Color>[Color(0xFF000000), Color(0xFFFFFFFF)],
                ),
                child: Text('g'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
