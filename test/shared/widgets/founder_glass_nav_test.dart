import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The bar's geometry, not its pixels: the goldens prove how it looks, these
// pin the numbers the look depends on - a 64dp bar whose 24dp icons clear its
// edges, and a tap target that is still a finger wide when the text scale is
// doubled. The bar is shorter than it was; the target is not.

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

Future<void> _pump(WidgetTester tester, {double textScale = 1}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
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
  testWidgets('no painted bar panel surrounds the floating icons', (
    tester,
  ) async {
    await _pump(tester);
    final nav = find.byType(FounderGlassNav);
    expect(
      find.descendant(of: nav, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    expect(
      find.descendant(of: nav, matching: find.byType(ClipRect)),
      findsNothing,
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

  testWidgets('the bar is 64dp above the system inset', (tester) async {
    await _pump(tester);
    expect(tester.getSize(find.byType(FounderGlassNav)).height, 64);
  });

  testWidgets('24dp icons clear both edges of the 64dp bar', (tester) async {
    await _pump(tester);
    final barTop = tester.getTopLeft(find.byType(FounderGlassNav)).dy;
    for (final id in _ids) {
      final icon = find
          .descendant(
            of: find.byKey(ValueKey('founder-nav-$id')),
            matching: find.byType(Icon),
          )
          .last;
      final size = tester.getSize(icon);
      final top = tester.getTopLeft(icon).dy - barTop;
      final bottom = 64 - (top + size.height);
      expect(size.height, 24, reason: id);
      expect(top, greaterThanOrEqualTo(8), reason: '$id top clear');
      expect(bottom, greaterThanOrEqualTo(8), reason: '$id bottom clear');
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
