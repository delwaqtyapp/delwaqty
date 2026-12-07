import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/glass_field.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The panel fill is one shipping value, the light field's numbers are the
/// measured ones, the shell gives up its surface, and the login keeps its own.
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

  testWidgets(
    'the fill moves away from the field in the direction of its ink',
    (WidgetTester tester) async {
      // Measured over the login scenes: a light field takes a tint darker than
      // the field under dark ink, a dark field a tint darker still under light
      // ink. A white fill on the dark field measured 2.04:1 for its light ink.
      final GlassFieldData light = GlassFieldData.softLight;
      expect(light.panelAlpha, 0.24);
      expect(light.panelFillColor, const Color(0xFF5B3DF0));

      final GlassFieldData dark = GlassFieldData.deep;
      expect(dark.panelAlpha, 0.50);
      expect(dark.panelFillColor, const Color(0xFF12062E));

      // The app as it stands keeps today's paint, which is the 0.40 flat path.
      expect(GlassFieldData.flatWhite.panelAlpha, kFlatWhitePanelAlpha);
    },
  );

  testWidgets('the light field carries the measured values', (
    WidgetTester tester,
  ) async {
    final GlassFieldData light = GlassFieldData.softLight;
    final LinearGradient scrim = light.scrim! as LinearGradient;
    expect(scrim.colors, <Color>[
      const Color(0x33FFFFFF),
      const Color(0x66FFFFFF),
      const Color(0x8CFFFFFF),
    ]);
    expect(light.panelBorder, const Color(0x992B1558));
    expect(light.panelBlur, 20);
    expect(light.panelAlpha, 0.24);
  });

  testWidgets('swapping the alpha moves alpha and nothing else', (
    WidgetTester tester,
  ) async {
    final GlassFieldData deep = GlassFieldData.deep;
    final GlassFieldData swapped = deep.withPanelAlpha(0.30);
    expect(swapped.panelAlpha, 0.30);
    expect(swapped.panelBlur, deep.panelBlur);
    expect(swapped.scrim, deep.scrim);
    expect(swapped.baseColor, deep.baseColor);
    expect(swapped.panelFillColor, deep.panelFillColor);
    expect(swapped.panelBorder, deep.panelBorder);
    expect(swapped.contentPrimary, deep.contentPrimary);
  });

  testWidgets('a panel on a field is translucent and blurred', (
    WidgetTester tester,
  ) async {
    await pumpField(tester, GlassFieldData.deep);
    expect(find.byType(BackdropFilter), findsWidgets);
    final Container panel = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere((Container c) {
          final Decoration? d = c.decoration;
          return d is BoxDecoration && d.color != null && d.border != null;
        });
    final BoxDecoration decoration = panel.decoration! as BoxDecoration;
    expect(decoration.color!.a, closeTo(GlassFieldData.deep.panelAlpha, 0.001));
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

  testWidgets('the login keeps its own scrim, not the field\'s', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: const AuthBackdrop(child: SizedBox()),
      ),
    );
    await tester.pump();

    final Iterable<DecoratedBox> boxes = tester.widgetList<DecoratedBox>(
      find.byType(DecoratedBox),
    );
    final List<LinearGradient> gradients = boxes
        .map((DecoratedBox b) => b.decoration)
        .whereType<BoxDecoration>()
        .map((BoxDecoration d) => d.gradient)
        .whereType<LinearGradient>()
        .toList();

    // The login's own light scrim, unchanged by anything in glass_field.dart.
    final bool hasLoginScrim = gradients.any(
      (LinearGradient g) =>
          g.colors.length == 3 &&
          g.colors[0] == const Color(0x66FFFFFF) &&
          g.colors[1] == const Color(0xB3FFFFFF) &&
          g.colors[2] == const Color(0xC7FFFFFF),
    );
    expect(
      hasLoginScrim,
      isTrue,
      reason: 'AuthBackdrop must still paint the login scrim, not the field',
    );
    // And the field's weakened scrim must not appear on the login.
    final bool hasFieldScrim = gradients.any(
      (LinearGradient g) =>
          g.colors.length == 3 && g.colors[0] == const Color(0x33FFFFFF),
    );
    expect(hasFieldScrim, isFalse);
  });
}
