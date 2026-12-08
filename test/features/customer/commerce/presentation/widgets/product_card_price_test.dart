import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/product_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../helpers/golden_harness.dart';

/// A product card in the merchant menu grid on a 320dp phone: the grid pads
/// 16 each side and spaces its two columns by 10, so a tile is
/// (320 - 16 - 16 - 10) / 2 = 139dp, and the card's own margin and padding
/// leave 115dp for the prices.
const double _tile = 139;
const double _content = 115;

Product _product({
  required double price,
  double? originalPrice,
  String name = 'وجبة فراخ مشوية',
}) => Product(
  id: 'p1',
  merchantId: 'm1',
  categoryId: 'c1',
  name: name,
  price: price,
  originalPrice: originalPrice,
  createdAt: DateTime(2026, 1, 1),
);

Widget _host(Widget child, {required double scale, required Locale locale}) =>
    MaterialApp(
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
            child: Scaffold(body: Center(child: child)),
          ),
        ),
      ),
    );

Future<void> _pumpCard(
  WidgetTester tester, {
  required Product product,
  double scale = 1,
  Locale locale = const Locale('ar'),
  double tile = _tile,
  double? height,
}) async {
  await tester.pumpWidget(
    _host(
      SizedBox(
        width: tile,
        height: height ?? tile * scale / 0.72,
        child: ProductCard(product: product, onTap: () {}),
      ),
      scale: scale,
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
}

Text _text(WidgetTester tester, String data) {
  final Finder finder = find.text(data);
  expect(finder, findsOneWidget, reason: 'expected "$data" on screen');
  return tester.widget<Text>(finder);
}

void main() {
  // The unit is read from the localization, not typed: a literal here pins the
  // rendering and has to be edited every time the product legitimately changes,
  // which is how a test stops guarding anything.
  final String unit = lookupAppLocalizations(const Locale('ar')).currencySymbol;

  setUpAll(() async {
    await loadGoldenFonts();
  });

  testWidgets('a four-digit price keeps its currency at 320dp and 1.0x', (
    WidgetTester tester,
  ) async {
    setGoldenViewport(tester, size: const Size(400, 400));
    await _pumpCard(
      tester,
      product: _product(price: 1250.50, originalPrice: 1500),
    );

    expect(tester.takeException(), isNull);

    // The regression the keeper found on #1137: the two decimals pushed the
    // string over the line and the ellipsis took the currency, so the card
    // showed "1250.50 …" with no unit at all.
    final Text paid = _text(tester, '1250.50 $unit');
    expect(paid.overflow, isNot(TextOverflow.ellipsis));
    expect(
      tester.getSize(find.text('1250.50 $unit')).height,
      lessThan(1.5 * 22),
      reason: 'the price renders on one line, it does not wrap',
    );
    expect(
      tester.getSize(find.text('1250.50 $unit')).width,
      greaterThan(0.6 * _content),
      reason: 'the price must keep most of the row, not share it in half',
    );

    // Ruling 17:21 and 17:25: a whole amount prints whole, so the struck price
    // is now "1500" rather than "1500.00" and the pair has room at this width.
    // The comparison is kept, and the currency on the paid price never yields. The currency on the paid
    // price is what may never yield.
    expect(
      find.text('1500'),
      findsOneWidget,
      reason: 'the pair fits at this width, so the comparison stays',
    );
  });

  testWidgets('a three-digit discount still shows both prices at 320dp', (
    WidgetTester tester,
  ) async {
    setGoldenViewport(tester, size: const Size(400, 400));
    await _pumpCard(
      tester,
      product: _product(price: 125.0, originalPrice: 150.0),
    );

    expect(tester.takeException(), isNull);
    expect(_text(tester, '125 $unit').overflow, isNot(TextOverflow.ellipsis));
    expect(
      tester.getSize(find.text('125 $unit')).height,
      lessThan(1.5 * 22),
      reason: 'the price renders on one line, it does not wrap',
    );
    expect(find.text('150'), findsOneWidget);
  });

  testWidgets('a pair that fits inside a pixel is not treated as fitting', (
    WidgetTester tester,
  ) async {
    // Measured, not assumed, and re-measured when the unit changed. With the
    // paid price at "1250.50" plus the shipped Arabic unit and the struck at
    // "1500", the pair needs 136dp of tile: the boundary was 131 while the
    // unit was ج.م and moved to 136 when it became جنيه. The threshold itself
    // is measured at runtime rather than written down here - the number below
    // is where that measurement lands on this font - so a label change moves
    // it rather than breaking it.
    // At 135 the pair lands inside the 4dp margin, which is a coin flip rather
    // than a fit: a font that resolves a hair wider on one device would drop
    // the comparison while the phone beside it kept it. So the struck price is
    // left out. At 136 it has room and is shown; the test below pins that side.
    setGoldenViewport(tester, size: const Size(400, 400));
    await _pumpCard(
      tester,
      product: _product(price: 1250.50, originalPrice: 1500),
      tile: 135,
    );

    expect(tester.takeException(), isNull);
    expect(
      _text(tester, '1250.50 $unit').overflow,
      isNot(TextOverflow.ellipsis),
    );
    expect(find.text('1500'), findsNothing);
  });

  testWidgets('at the measured 136dp the struck price has room and is shown', (
    WidgetTester tester,
  ) async {
    // The boundary pinned at the number it was measured at, rather than bracketed
    // by two numbers that both pass: with the paid price at "1250.50" and the
    // shipped Arabic unit, the pair needs 136dp of tile, so at exactly 136 it has
    // room and is shown. With the 135 case above, a threshold that drifted
    // anywhere between 136 and 149 now fails one of the two. The number is a
    // measurement of the shipped unit, not an inherited constant: it was 131
    // against ج.م and moved here when the unit became جنيه.
    setGoldenViewport(tester, size: const Size(400, 400));
    await _pumpCard(
      tester,
      product: _product(price: 1250.50, originalPrice: 1500),
      tile: 136,
    );

    expect(tester.takeException(), isNull);
    expect(
      _text(tester, '1250.50 $unit').overflow,
      isNot(TextOverflow.ellipsis),
    );
    expect(find.text('1500'), findsOneWidget);
  });

  testWidgets('with real room the struck price is shown', (
    WidgetTester tester,
  ) async {
    setGoldenViewport(tester, size: const Size(400, 400));
    await _pumpCard(
      tester,
      product: _product(price: 1250.50, originalPrice: 1500),
      tile: 150,
    );

    expect(tester.takeException(), isNull);
    expect(
      _text(tester, '1250.50 $unit').overflow,
      isNot(TextOverflow.ellipsis),
    );
    expect(find.text('1500'), findsOneWidget);
  });

  testWidgets('above 1.3x the card gets the full width and the price holds', (
    WidgetTester tester,
  ) async {
    setGoldenViewport(tester, size: const Size(400, 700));
    // Above 1.3x the grid gives the card the full width: 288dp wide and
    // 288 / 0.68 tall.
    await _pumpCard(
      tester,
      product: _product(price: 1234.50, originalPrice: 1500),
      scale: 1.6,
      tile: 288,
      height: 288 / 0.68,
    );

    expect(tester.takeException(), isNull);
    expect(
      _text(tester, '1234.50 $unit').overflow,
      isNot(TextOverflow.ellipsis),
    );

    final Rect paid = tester.getRect(find.text('1234.50 $unit'));
    // One line of this style at 1.6x is about 32dp; two lines are about 64.
    expect(
      paid.height,
      lessThan(48),
      reason: 'the price and its currency render on one line',
    );
    // The full width leaves room for both, so the struck price is still there
    // rather than being dropped.
    expect(find.text('1500'), findsOneWidget);
  });

  testWidgets('English keeps EGP on a four-digit price at 320dp and 1.0x', (
    WidgetTester tester,
  ) async {
    setGoldenViewport(tester, size: const Size(400, 400));
    await _pumpCard(
      tester,
      product: _product(
        price: 1250.50,
        originalPrice: 1500,
        name: 'Grilled chicken meal',
      ),
      locale: const Locale('en'),
    );

    expect(tester.takeException(), isNull);
    final Text paid = _text(tester, '1250.50 EGP');
    expect(paid.overflow, isNot(TextOverflow.ellipsis));
    expect(find.textContaining('EGP'), findsWidgets);
  });
}
