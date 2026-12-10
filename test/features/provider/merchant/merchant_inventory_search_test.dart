import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_inventory_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';

MerchantStockItem _item(
  String id,
  String name, {
  String? barcode,
  String? nameAr,
  int stock = 5,
}) => MerchantStockItem(
  productId: id,
  productName: name,
  price: 10,
  isAvailable: true,
  stockQuantity: stock,
  reservedQuantity: 0,
  lowStockThreshold: 2,
  isInStock: stock > 0,
  barcode: barcode,
  nameAr: nameAr,
);

void main() {
  final l10n = AppLocalizationsAr();

  group('stockItemMatchesQuery', () {
    test('an empty query matches every row', () {
      expect(stockItemMatchesQuery(_item('1', 'شاي'), ''), isTrue);
      expect(stockItemMatchesQuery(_item('1', 'شاي'), '   '), isTrue);
    });

    test('a name matches at any position and in any case', () {
      final item = _item('1', 'Ahmed Tea 500g');
      expect(stockItemMatchesQuery(item, 'ahmed'), isTrue);
      expect(stockItemMatchesQuery(item, 'TEA'), isTrue);
      expect(stockItemMatchesQuery(item, '500g'), isTrue);
      expect(stockItemMatchesQuery(item, 'coffee'), isFalse);
    });

    test('the Arabic name matches', () {
      final item = _item('1', 'Ahmed Tea', nameAr: 'شاي أحمد');
      expect(stockItemMatchesQuery(item, 'أحمد'), isTrue);
      expect(stockItemMatchesQuery(item, 'قهوة'), isFalse);
    });

    test('a board row carries barcode and Arabic name into the row', () {
      final item = stockItemFromBoardRow({
        'id': 'p1',
        'name': 'Tea',
        'name_ar': 'شاي',
        'barcode': '6221001',
        'total': 4,
        'reorder_level': 2,
      });
      expect(item.barcode, '6221001');
      expect(item.nameAr, 'شاي');
      expect(stockItemMatchesQuery(item, '6221001'), isTrue);
      expect(stockItemMatchesQuery(item, 'شاي'), isTrue);
    });

    test('a barcode matches as a substring, after normalization', () {
      final item = _item('1', 'شاي', barcode: '6221001');
      expect(stockItemMatchesQuery(item, '6221001'), isTrue);
      expect(stockItemMatchesQuery(item, '  6221001 '), isTrue);
      // A partial code matches, exactly as it does in the cashier's box: the
      // merchant learns one search behaviour across the app.
      expect(stockItemMatchesQuery(item, '6221'), isTrue);
      expect(stockItemMatchesQuery(item, '9999'), isFalse);
    });

    test('copyWith keeps the search fields', () {
      final copy = _item(
        '1',
        'Tea',
        barcode: '6221001',
        nameAr: 'شاي',
      ).copyWith(stockQuantity: 9);
      expect(copy.barcode, '6221001');
      expect(copy.nameAr, 'شاي');
      expect(stockItemMatchesQuery(copy, '6221001'), isTrue);
    });

    test('a product without a barcode never matches a code', () {
      expect(stockItemMatchesQuery(_item('1', 'شاي'), '6221001'), isFalse);
    });
  });

  Future<void> pump(
    WidgetTester tester, {
    required List<MerchantStockItem> items,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
          merchantStockProvider.overrideWith((ref, id) async => items),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const MerchantInventoryPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('search narrows the list by name', (tester) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة'), _item('3', 'سكر')],
    );
    await tester.enterText(find.byType(TextField).first, 'قهو');
    await tester.pump();
    expect(find.text('قهوة'), findsOneWidget);
    expect(find.text('شاي'), findsNothing);
    expect(find.text('سكر'), findsNothing);
  });

  testWidgets('search finds a product by its scanned barcode', (tester) async {
    await pump(
      tester,
      items: [
        _item('1', 'شاي', barcode: '6221001'),
        _item('2', 'قهوة', barcode: '6221002'),
      ],
    );
    await tester.enterText(find.byType(TextField).first, '6221002');
    await tester.pump();
    expect(find.text('قهوة'), findsOneWidget);
    expect(find.text('شاي'), findsNothing);
  });

  testWidgets('clearing the field brings the whole list back', (tester) async {
    await pump(tester, items: [_item('1', 'شاي'), _item('2', 'قهوة')]);
    await tester.enterText(find.byType(TextField).first, 'قهو');
    await tester.pump();
    expect(find.text('شاي'), findsNothing);
    await tester.tap(find.byTooltip(l10n.clear));
    await tester.pump();
    expect(find.text('شاي'), findsOneWidget);
    expect(find.text('قهوة'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      isEmpty,
    );
  });

  testWidgets('a query that matches nothing says so', (tester) async {
    await pump(tester, items: [_item('1', 'شاي')]);
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pump();
    expect(find.text('شاي'), findsNothing);
    expect(find.text(l10n.inventoryNoSearchResults), findsOneWidget);
  });
}
