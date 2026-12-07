import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/glass_field.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The panel fill is one token with two values, and the shell gives up its own
/// surface so the field shows through the bars.
void main() {
  Future<void> pumpField(WidgetTester tester, GlassFieldData field) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: field.applyTo(AppTheme.lightTheme()),
        home: GlassFieldScope(
          data: field,
          child: Scaffold(
            appBar: AppBar(title: const Text('t')),
            body: Center(child: GlassCard(child: const Text('x'))),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the two fills differ only in alpha and blur', (
    WidgetTester tester,
  ) async {
    const GlassPanelFill reference = GlassPanelFill.reference;
    const GlassPanelFill blurred = GlassPanelFill.blurred;
    expect(reference.alpha, 0.93);
    expect(reference.blur, 0);
    expect(reference.usesBlur, isFalse);
    expect(blurred.alpha, 0.4);
    expect(blurred.blur, 16);
    expect(blurred.usesBlur, isTrue);

    final GlassFieldData deep = GlassFieldData.deep;
    final GlassFieldData swapped = deep.withPanelFill(blurred);
    expect(swapped.panelFill, blurred);
    // Nothing else moved: same kind, scrim, base, colours, border.
    expect(swapped.kind, deep.kind);
    expect(swapped.scrim, deep.scrim);
    expect(swapped.baseColor, deep.baseColor);
    expect(swapped.panelFillColor, deep.panelFillColor);
    expect(swapped.panelBorder, deep.panelBorder);
    expect(swapped.contentPrimary, deep.contentPrimary);
  });

  testWidgets('the reference fill paints at 0.93 and installs no blur', (
    WidgetTester tester,
  ) async {
    await pumpField(tester, GlassFieldData.deep);
    expect(
      find.byType(BackdropFilter),
      findsNothing,
      reason: 'the login reference has no blur',
    );

    final Iterable<Container> containers = tester.widgetList<Container>(
      find.byType(Container),
    );
    final Container panel = containers.firstWhere((Container c) {
      final Decoration? d = c.decoration;
      return d is BoxDecoration && d.color != null && d.border != null;
    });
    final BoxDecoration decoration = panel.decoration! as BoxDecoration;
    expect(decoration.color!.a, closeTo(0.93, 0.001));
  });

  testWidgets('the blurred fill puts the blur back and drops the alpha', (
    WidgetTester tester,
  ) async {
    await pumpField(
      tester,
      GlassFieldData.deep.withPanelFill(GlassPanelFill.blurred),
    );
    expect(find.byType(BackdropFilter), findsWidgets);
  });

  testWidgets('the shell bars stop painting their own surface', (
    WidgetTester tester,
  ) async {
    await pumpField(tester, GlassFieldData.deep);
    final ThemeData theme = Theme.of(tester.element(find.byType(GlassCard)));
    expect(theme.appBarTheme.backgroundColor, Colors.transparent);
    expect(theme.appBarTheme.scrolledUnderElevation, 0);
    expect(theme.scaffoldBackgroundColor, Colors.transparent);
    expect(theme.bottomAppBarTheme.color, Colors.transparent);
  });

  testWidgets('the flat white field leaves the theme exactly as it was', (
    WidgetTester tester,
  ) async {
    final ThemeData base = AppTheme.lightTheme();
    expect(GlassFieldData.flatWhite.applyTo(base), same(base));
  });
}
