// The customer bottom bar the founder asked for: no black, a light blur, the
// four destinations, an 8dp fade at the top so content runs under it.
//
// Rendered over a page scrolled to the bar's edge, because that is the case
// the bar exists for: content must show through the glass, not be cut by a
// frame. Day and night, 390 wide.
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

class _Module implements FeatureModule {
  _Module(this.id, this.icon, this.label);
  @override
  final String id;
  @override
  final IconData icon;
  final String label;

  @override
  String name(BuildContext context) => label;
  @override
  bool get isNavModule => true;
  @override
  int get navPriority => 0;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  final modules = [
    _Module('home', Icons.home_rounded, 'الرئيسية'),
    _Module('orders', Icons.receipt_long_rounded, 'طلباتي'),
    _Module('cart', Icons.shopping_cart_rounded, 'السلة'),
    _Module('profile', Icons.person_rounded, 'حسابي'),
  ];

  Future<void> pump(WidgetTester tester, {required bool dark}) async {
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
        home: Scaffold(
          body: Stack(
            children: [
              // Busy content that runs under the bar: the bar has to be seen
              // over it, not over an empty background.
              ListView.builder(
                padding: const EdgeInsets.only(bottom: 40),
                itemCount: 14,
                itemBuilder: (context, i) => Container(
                  height: 64,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsetsDirectional.only(start: 16),
                  child: Text('عنصر ${i + 1}'),
                ),
              ),
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                child: RepaintBoundary(
                  key: const ValueKey('capture'),
                  child: FounderGlassNav(
                    navModules: modules,
                    selectedIndex: 0,
                    ordersIndex: 1,
                    showOrdersDot: true,
                    onDestinationSelected: (_) {},
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  for (final dark in [false, true]) {
    final name = dark ? 'dark' : 'light';
    testWidgets('founder glass nav 390 $name', (tester) async {
      await pump(tester, dark: dark);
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
