import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/premium_merchant_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
