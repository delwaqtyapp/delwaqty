// The customer bottom bar the founder asked for: no black, a blur, a fill of
// 6% in light and 14% in dark, the four destinations, and an 8dp fade at the
// top so content runs under it.
//
// Rendered over a page scrolled to the bar's edge, because that is the case
// the bar exists for: content must show through the glass, not be cut by a
// frame. Day and night, 390 wide.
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
                // Busy content that runs under the bar: the bar has to be seen
                // over it, not over an empty background.
                // Saturated cards on purpose: the glass has to show colour
                // bleeding through, blurred, and pale content proves nothing
                // about a blur. Same idea as the offers rail in the approved
                // render.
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
      // Put content under the bar: the glass has to show it, blurred.
      await tester.drag(find.byType(ListView), const Offset(0, -260));
      await tester.pumpAndSettle();
    }
  }

  for (final dark in [false, true]) {
    for (final scrolled in [false, true]) {
      final name =
          '${dark ? 'dark' : 'light'}_${scrolled ? 'scrolled' : 'rest'}';
      testWidgets('founder glass nav 390 $name', (tester) async {
        await pump(tester, dark: dark, scrolled: scrolled);
        expect(find.byIcon(Icons.home_rounded), findsOneWidget);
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
