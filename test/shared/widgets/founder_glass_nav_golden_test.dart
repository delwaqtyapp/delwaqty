// The customer bottom bar is a transparent row: the four icons sit on the
// page background with no blur, fill, gradient or border. These renders use
// saturated page content behind the row, in both themes, at 390 wide.
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  List<FounderNavDestination> destinations() => [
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
      // Component-fixture state only. The active app shell supplies no dot.
      showDot: true,
      onTap: () {},
    ),
    FounderNavDestination(
      id: 'profile',
      icon: Icons.person_outline_rounded,
      selectedIcon: Icons.person_rounded,
      label: 'حسابي',
      onTap: () {},
    ),
  ];

  Future<void> pump(
    WidgetTester tester, {
    required bool dark,
    bool scrolled = false,
  }) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
        darkTheme: AppTheme.darkTheme(fontFamily: 'Cairo'),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: RepaintBoundary(
          key: const ValueKey('capture'),
          child: Scaffold(
            body: Stack(
              children: [
                // Saturated page content shows directly behind the icons;
                // this test guards against restoring a painted nav panel.
                ListView.builder(
                  padding: const EdgeInsets.only(bottom: 40),
                  itemCount: 12,
                  itemBuilder: (context, i) {
                    const palette = [
                      Color(0xFF16A34A),
                      Color(0xFFEC4899),
                      Color(0xFFF59E0B),
                      Color(0xFF2563EB),
                      Color(0xFF7C3AED),
                      Color(0xFFF97316),
                    ];
                    return Container(
                      height: 96,
                      margin: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            palette[i % palette.length],
                            palette[(i + 1) % palette.length],
                          ],
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      alignment: AlignmentDirectional.centerStart,
                      padding: const EdgeInsetsDirectional.only(start: 20),
                      child: const Text(
                        'عرض اليوم',
                        style: TextStyle(color: Colors.white, fontSize: 18),
                      ),
                    );
                  },
                ),
                PositionedDirectional(
                  start: 0,
                  end: 0,
                  bottom: 0,
                  child: FounderGlassNav(destinations: destinations()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    if (scrolled) {
      // Put content under the row; its colors remain visible directly behind
      // the floating icons.
      await tester.drag(find.byType(ListView), const Offset(0, -260));
      await tester.pumpAndSettle();
    }
  }

  for (final dark in [false, true]) {
    for (final scrolled in [false, true]) {
      final name =
          '${dark ? 'dark' : 'light'}_${scrolled ? 'scrolled' : 'rest'}';
      testWidgets('founder floating nav 390 $name', (tester) async {
        await pump(tester, dark: dark, scrolled: scrolled);
        final homeDestination = find.byKey(const ValueKey('founder-nav-home'));
        for (final size in const [24.0, 26.0]) {
          expect(
            find.descendant(
              of: homeDestination,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Icon &&
                    widget.icon == Icons.home_rounded &&
                    widget.size == size,
              ),
            ),
            findsOneWidget,
            reason: 'home glyph layer at $size dp',
          );
        }
        // expectEveryGlyphHasALoadedFont lands with the harness patch; until
        // then the capture is checked by eye for boxes.
        await expectLater(
          find.byKey(const ValueKey('capture')),
          matchesGoldenFile('goldens/founder_glass_nav_390_$name.png'),
        );
      });
    }
  }
}
