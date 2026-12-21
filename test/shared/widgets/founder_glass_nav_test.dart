import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The bar's geometry, not its pixels: the goldens prove how it looks, these
// pin the numbers the look depends on - a 64dp slot whose glyphs are 25.5dp
// with their centres 42dp above the bar's bottom edge, one feathered blur band
// under them, and a tap target that is still a finger wide when the text scale
// is doubled.

const _ids = ['home', 'cart', 'orders', 'profile'];

List<FounderNavDestination> _destinations() => [
  FounderNavDestination(
    id: 'home',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
    label: 'الرئيسية',
    selected: true,
    onTap: () {},
  ),
  FounderNavDestination(
    id: 'cart',
    icon: Icons.shopping_cart_outlined,
    label: 'السلة',
    onTap: () {},
  ),
  FounderNavDestination(
    id: 'orders',
    icon: Icons.receipt_long_outlined,
    label: 'طلباتي',
    showDot: true,
    onTap: () {},
  ),
  FounderNavDestination(
    id: 'profile',
    icon: Icons.person_outline_rounded,
    label: 'حسابي',
    onTap: () {},
  ),
];

Future<void> _pump(
  WidgetTester tester, {
  double textScale = 1,
  double bottomInset = 0,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          padding: EdgeInsets.only(bottom: bottomInset),
          viewPadding: EdgeInsets.only(bottom: bottomInset),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: FounderGlassNav(destinations: _destinations()),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('the only surface is the feathered blur band', (tester) async {
    await _pump(tester);
    final nav = find.byType(FounderGlassNav);
    // The band is the bar's one painted surface: a BackdropFilter feathered by
    // a ShaderMask. No card, pill, panel, border or fill sits behind an item.
    expect(
      find.descendant(of: nav, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: nav, matching: find.byType(ShaderMask)),
      findsOneWidget,
    );
    // This fixture has one circle for the orders dot and no other Container.
    expect(
      find.descendant(of: nav, matching: find.byType(Container)),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Container>(
            find.descendant(of: nav, matching: find.byType(Container)),
          )
          .key,
      const ValueKey('founder-nav-orders-dot'),
    );
  });

  testWidgets('the band is 27dp tall, feathered over its top 8dp', (
    tester,
  ) async {
    await _pump(tester);
    final nav = tester.getRect(find.byType(FounderGlassNav));
    final band = tester.getRect(
      find.descendant(
        of: find.byType(FounderGlassNav),
        matching: find.byType(BackdropFilter),
      ),
    );
    expect(band.height, FounderGlassNav.bandHeight);
    expect(band.bottom, nav.bottom);
    expect(FounderGlassNav.bandFeather, 8);
    expect(FounderGlassNav.bandSigma, 6);
  });

  testWidgets('with a 34dp home indicator the band moves above it', (
    tester,
  ) async {
    // The defect this guards: a band pinned to the physical bottom hides behind
    // the gesture bar on a real phone and no inset-0 golden can see it. Inside
    // the SafeArea it rests above the indicator, behind the glyphs, where the
    // approved frame puts it.
    await _pump(tester, bottomInset: 34);
    final nav = tester.getRect(find.byType(FounderGlassNav));
    final band = tester.getRect(
      find.descendant(
        of: find.byType(FounderGlassNav),
        matching: find.byType(BackdropFilter),
      ),
    );
    // The SafeArea lives inside the widget, so the widget itself still reaches
    // the bottom of the screen and the inset is consumed within it: the bar's
    // own bottom edge, and the band with it, stops 34dp higher.
    expect(nav.bottom, 844);
    expect(nav.height, FounderGlassNav.barHeight + 34);
    expect(band.bottom, nav.bottom - 34);
    expect(band.height, FounderGlassNav.bandHeight);
    final icon = find
        .descendant(
          of: find.byKey(const ValueKey('founder-nav-home')),
          matching: find.byType(Icon),
        )
        .last;
    expect(
      band.bottom - tester.getRect(icon).center.dy,
      closeTo(FounderGlassNav.glyphCentre, 0.01),
    );
  });

  testWidgets('the bar is 64dp above the system inset', (tester) async {
    await _pump(tester);
    expect(tester.getSize(find.byType(FounderGlassNav)).height, 64);
  });

  testWidgets('every glyph is 25.5dp with its centre 42dp up', (tester) async {
    await _pump(tester);
    final nav = tester.getRect(find.byType(FounderGlassNav));
    for (final id in _ids) {
      final icon = find
          .descendant(
            of: find.byKey(ValueKey('founder-nav-$id')),
            matching: find.byType(Icon),
          )
          .last;
      final rect = tester.getRect(icon);
      expect(rect.width, FounderGlassNav.glyphSize, reason: id);
      expect(rect.height, FounderGlassNav.glyphSize, reason: id);
      expect(
        nav.bottom - rect.center.dy,
        closeTo(FounderGlassNav.glyphCentre, 0.01),
        reason: '$id centre sits glyphCentre above the bar bottom',
      );
    }
  });

  testWidgets('no glyph carries a painted box behind it', (tester) async {
    await _pump(tester);
    for (final id in _ids) {
      final destination = find.byKey(ValueKey('founder-nav-$id'));
      // A Container paints its decoration through a DecoratedBox, so the dot is
      // one of each. Everything decorated inside a destination has to be the
      // dot itself: nothing else may be painted behind a glyph.
      final decorated = find.descendant(
        of: destination,
        matching: find.byType(DecoratedBox),
      );
      final dot = find.byKey(ValueKey('founder-nav-$id-dot'));
      final dotDecorated = dot.evaluate().isEmpty
          ? 0
          : find
                .descendant(of: dot, matching: find.byType(DecoratedBox))
                .evaluate()
                .length;
      expect(
        decorated.evaluate().length,
        dotDecorated,
        reason: '$id: only the dot may paint, never the glyph',
      );
      expect(
        find.descendant(of: destination, matching: find.byType(Material)),
        findsNothing,
        reason: '$id: no Material behind the glyph',
      );
      expect(
        find.descendant(of: destination, matching: find.byType(Card)),
        findsNothing,
        reason: '$id: no Card behind the glyph',
      );
    }
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('every destination is a 48dp target at ${scale}x text', (
      tester,
    ) async {
      await _pump(tester, textScale: scale);
      for (final id in _ids) {
        final target = tester.getSize(find.byKey(ValueKey('founder-nav-$id')));
        expect(
          target.height,
          greaterThanOrEqualTo(48),
          reason: '$id is ${target.height}dp tall at ${scale}x text',
        );
        expect(
          target.width,
          greaterThanOrEqualTo(48),
          reason: '$id is ${target.width}dp wide at ${scale}x text',
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
}
