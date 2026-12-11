import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_pos_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// A product with no stock count is untracked, not sold out.
///
/// `products.stock_quantity` is nullable and the server reads NULL as
/// "always sellable, never decremented". Reading it as 0 in the POS made an
/// untracked product unsellable at the till and showed "Quantity: 0" for a
/// product nobody had counted.
final _products = <Map<String, dynamic>>[
  {
    'id': 'p-untracked',
    'name': 'Untracked bread',
    'price': 10.0,
    'stock_quantity': null,
    'is_available': true,
    'barcode': '111',
    'image_url': '',
    'category': 'Bakery',
  },
  {
    'id': 'p-zero',
    'name': 'Counted out',
    'price': 12.0,
    'stock_quantity': 0,
    'is_available': true,
    'barcode': '222',
    'image_url': '',
    'category': 'Bakery',
  },
  {
    'id': 'p-one',
    'name': 'One loaf left',
    'price': 14.0,
    'stock_quantity': 1,
    'is_available': true,
    'barcode': '333',
    'image_url': '',
    'category': 'Bakery',
  },
];

Widget _app() => ProviderScope(
  overrides: <Override>[
    providerMerchantIdProvider.overrideWith((_) async => 'm1'),
    merchantProductsProvider.overrideWith((_) async => _products),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: const MerchantPosPage(),
  ),
);

/// The cart line's own count: the number between the - and + buttons.
String _cartCount(WidgetTester t) {
  final row = find
      .ancestor(
        of: find.byIcon(Icons.add_circle_outline),
        matching: find.byType(Row),
      )
      .first;
  final counts = t
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .map((w) => w.data)
      .whereType<String>()
      .where((d) => int.tryParse(d) != null)
      .toList();
  return counts.single;
}

void main() {
  testWidgets('an untracked product is not shown as a zero count', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(_app());
    await t.pumpAndSettle();

    expect(find.text('Not tracked'), findsOneWidget);
    expect(find.text('Quantity: 0'), findsOneWidget); // the counted-out one
    expect(find.text('Quantity: 1'), findsOneWidget); // the counted one
  });

  testWidgets('an untracked tile is live and a zero-count one is dimmed', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(_app());
    await t.pumpAndSettle();

    // The tile dims and refuses the tap only when the count says sold out.
    // Reading a null count as 0 dimmed and killed every untracked product.
    double tileOpacity(String name) => t
        .widget<Opacity>(
          find
              .ancestor(
                of: find.text(name).first,
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;

    expect(tileOpacity('Untracked bread'), 1.0);
    expect(tileOpacity('Counted out'), lessThan(1.0));
  });

  // The fifth read of the same pattern: the cart's + stepper. Tapping the tile
  // still added another unit while + froze at one, because the stepper read a
  // null count as 0.
  testWidgets('an untracked product can be stepped up in the cart', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(_app());
    await t.pumpAndSettle();

    await t.tap(find.text('Untracked bread').first);
    await t.pumpAndSettle();
    expect(_cartCount(t), '1');

    await t.tap(find.byIcon(Icons.add_circle_outline));
    await t.pumpAndSettle();
    expect(_cartCount(t), '2');
  });

  testWidgets('a counted product still stops at its count in the cart', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(_app());
    await t.pumpAndSettle();

    await t.tap(find.text('One loaf left').first);
    await t.pumpAndSettle();
    expect(_cartCount(t), '1');

    await t.tap(find.byIcon(Icons.add_circle_outline));
    await t.pumpAndSettle();
    expect(_cartCount(t), '1');
  });
}
