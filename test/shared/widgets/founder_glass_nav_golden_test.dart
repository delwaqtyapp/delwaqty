// The customer bottom bar: four glyphs over a feathered band of blurred page.
// There is no card, pill, panel or fill behind any item; the selected glyph is
// the filled twin lit in the accent colour, the rest are outline glyphs over a
// halo of the opposite tone. These renders use saturated page content behind
// the row, in both themes, at 390 wide.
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
                // Saturated page content runs under the band and the glyphs;
                // this test guards against restoring a painted nav panel while
                // keeping the band honest about what it blurs.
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
      // Put content under the row; its colours show through the band and the
      // selected glyph stays lit over them.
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
        // The selected glyph is one icon painted in three layers: a wide glow,
        // a tight glow and the glyph itself, all at the approved size.
        final layers = find.descendant(
          of: homeDestination,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Icon &&
                widget.icon == Icons.home_rounded &&
                widget.size == FounderGlassNav.glyphSize,
          ),
        );
        expect(layers, findsNWidgets(3), reason: 'selected glyph layers');
        await expectGoldenMatches(
          tester,
          find.byKey(const ValueKey('capture')),
          'goldens/founder_glass_nav_390_$name.png',
        );
      });
    }
  }
}
