import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/premium_merchant_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

Widget _app(Widget child, {bool dark = false}) {
  return ProviderScope(
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  );
}

PremiumMerchantCard _card({
  double rating = 4.8,
  String? ribbonLabel,
  bool vertical = false,
}) {
  return PremiumMerchantCard(
    name: 'مطعم حلة مصريو',
    typeLabel: 'أكلات مصرية',
    emoji: '🍲',
    color: Colors.deepPurple,
    open: true,
    openLabel: 'مفتوح',
    rating: rating,
    ratingCount: 120,
    ribbonLabel: ribbonLabel,
    deliveryLabel: '15 دقيقة',
    feeLabel: '20 ج.م',
    vertical: vertical,
    onTap: () {},
  );
}

void main() {
  testWidgets('premium card shows rating chip and delivery bar', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_card()));
    await tester.pump();
    expect(find.text('مطعم حلة مصريو'), findsOneWidget);
    expect(find.text('أكلات مصرية'), findsOneWidget);
    expect(find.text('4.8 (120)'), findsOneWidget);
    expect(find.text('15 دقيقة'), findsOneWidget);
    expect(find.text('20 ج.م'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no rating or ribbon data renders no chip or ribbon', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_card(rating: 0)));
    await tester.pump();
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(find.textContaining('خصم'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ribbon renders only when a real label is supplied', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_card(ribbonLabel: 'مميزة')));
    await tester.pump();
    expect(find.text('مميزة'), findsOneWidget);
  });

  testWidgets('vertical card renders in dark mode without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(SizedBox(width: 160, child: _card(vertical: true)), dark: true),
    );
    await tester.pump();
    expect(find.text('مطعم حلة مصريو'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('discovery tabs report the tapped tab', (tester) async {
    int? tapped;
    await tester.pumpWidget(
      _app(
        PremiumDiscoveryTabs(
          labels: const ['الأعلى تقييماً', 'الأكثر طلباً', 'المفضلة'],
          icons: const [
            Icons.star_rounded,
            Icons.local_fire_department_rounded,
            Icons.favorite_rounded,
          ],
          selectedIndex: 0,
          onSelected: (i) => tapped = i,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('المفضلة'));
    await tester.pump();
    expect(tapped, 2);
    expect(tester.takeException(), isNull);
  });

  // UI HOLD 7630343532: dark home idle tabs sit over the light hero
  // melt, so overLightMelt takes the light lavender pill + dark ink;
  // the default (restaurants) dark tabs keep the night ink/surface.
  testWidgets('dark idle tabs over the home melt use dark ink', (tester) async {
    PremiumDiscoveryTabs tabs({required bool overLightMelt}) {
      return PremiumDiscoveryTabs(
        labels: const ['الأعلى تقييماً', 'الأكثر طلباً', 'المفضلة'],
        icons: const [
          Icons.star_rounded,
          Icons.local_fire_department_rounded,
          Icons.favorite_rounded,
        ],
        selectedIndex: 0,
        onSelected: (_) {},
        overLightMelt: overLightMelt,
      );
    }

    Color idleLabelColor() {
      final text = tester.widget<Text>(find.text('المفضلة'));
      return text.style!.color!;
    }

    await tester.pumpWidget(_app(tabs(overLightMelt: true), dark: true));
    await tester.pump();
    expect(idleLabelColor(), HomeGlass.tabIdleMeltText);
    final meltPill = tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .map((c) => (c.decoration! as BoxDecoration).color)
        .whereType<Color>();
    expect(meltPill, contains(HomeGlass.tabIdleMeltTint));

    await tester.pumpWidget(_app(tabs(overLightMelt: false), dark: true));
    await tester.pump();
    expect(idleLabelColor(), HomeGlass.tabInactiveText(true));
    expect(tester.takeException(), isNull);
  });

  // Visual defect 3 (2026-12-16): a photo-less card must read as
  // filled, not as dead space -- the fallback gradient is a full
  // three-stop wash in the merchant colour with a glass highlight.
  // The golden pins that fill so it cannot silently fade back.
  testWidgets('photo-less vertical card fallback golden (ar light)', (
    tester,
  ) async {
    await loadGoldenFonts(cairoWeights: const [400, 700, 800]);
    await drainSystemFontsChange(tester);
    setGoldenViewport(tester, size: const Size(390, 420));
    await tester.pumpWidget(
      _app(
        RepaintBoundary(
          key: const ValueKey('fallback-capture'),
          child: SizedBox(
            width: 175,
            height: 252,
            child: _card(vertical: true),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('🍲'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byKey(const ValueKey('fallback-capture')),
      matchesGoldenFile('goldens/premium_card_fallback_ar_light.png'),
    );
  });
}
