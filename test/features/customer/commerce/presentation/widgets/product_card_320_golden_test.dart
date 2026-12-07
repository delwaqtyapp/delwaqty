import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/product_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../helpers/golden_harness.dart';

/// A 320dp phone at text scale 1, the smallest screen the app supports and the
/// scale the suite had no coverage for. The grid is the merchant menu grid:
/// two columns at 1x, one column above 1.3x so a price keeps its currency on
/// one line.
const double _screenWidth = 320;

Product _product(String id, String name, double price, [double? original]) =>
    Product(
      id: id,
      merchantId: 'm1',
      categoryId: 'c1',
      name: name,
      price: price,
      originalPrice: original,
      createdAt: DateTime(2026, 1, 1),
    );

final List<Product> _products = <Product>[
  _product('p1', 'وجبة فراخ مشوية', 1250.50, 1500.00),
  _product('p2', 'Grilled chicken meal', 1250.50, 1500.00),
  _product('p3', 'عصير مانجو طازج', 125.00, 150.00),
  _product('p4', 'Fresh mango juice', 125.00, 150.00),
  _product('p5', 'طبق مشاوي كبير', 12345.50, 15000.00),
  _product('p6', 'Large mixed grill', 99.99),
];

Widget _app(Locale locale, {double scale = 1, int columns = 2}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: ThemeData(fontFamily: 'Cairo', useMaterial3: true),
  home: Builder(
    builder: (BuildContext context) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: Directionality(
        textDirection: locale.languageCode == 'ar'
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: const Color(0xFFF6F4F8),
          body: SizedBox(
            width: _screenWidth,
            height: 620,
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: columns == 1 ? 0.68 : 0.72 / scale,
              ),
              itemCount: _products.length,
              itemBuilder: (BuildContext context, int index) =>
                  ProductCard(product: _products[index], onTap: () {}),
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(() async {
    await loadGoldenFonts();
  });

  for (final String code in <String>['ar', 'en']) {
    testWidgets('product card grid at 320dp, 1.0x, $code', (
      WidgetTester tester,
    ) async {
      setGoldenViewport(tester, size: const Size(_screenWidth, 620));
      await tester.pumpWidget(_app(Locale(code)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      // The currency is on every card: a price without its unit is the defect
      // this guards.
      final String symbol = code == 'ar' ? 'ج.م' : 'EGP';
      expect(find.textContaining(symbol), findsWidgets);

      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/product_card_320_$code.png'),
      );
    });
  }

  testWidgets('product card grid at 320dp, 1.6x, one column, ar', (
    WidgetTester tester,
  ) async {
    setGoldenViewport(tester, size: const Size(_screenWidth, 620));
    await tester.pumpWidget(_app(const Locale('ar'), scale: 1.6, columns: 1));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('ج.م'), findsWidgets);

    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/product_card_320_16x_ar.png'),
    );
  });
}
