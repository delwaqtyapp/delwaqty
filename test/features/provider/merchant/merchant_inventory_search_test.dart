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
  String? category,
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
  category: category,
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

    test('the Arabic name and the category match, like the cashier search', () {
      final item = _item(
        '1',
        'Ahmed Tea',
        nameAr: 'شاي أحمد',
        category: 'مشروبات',
      );
      expect(stockItemMatchesQuery(item, 'شاي'), isTrue);
      expect(stockItemMatchesQuery(item, 'مشروب'), isTrue);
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

    test('a product without a barcode never matches a code', () {
      expect(stockItemMatchesQuery(_item('1', 'شاي'), '6221001'), isFalse);
    });
  });

  Future<void> pump(
    WidgetTester tester, {
    required List<MerchantStockItem> items,
    int? total,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
          merchantStockProvider.overrideWith((ref, id) async => items),
          merchantStockTotalProvider.overrideWith((ref, id) async => total),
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

  testWidgets('the notice states the page and the catalog, in one sentence', (
    tester,
  ) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة'), _item('3', 'سكر')],
      total: 1500,
    );
    // The composed sentence, not a fragment: this is the string that carries
    // the claim, so a notice printing the wrong number must fail here.
    expect(find.text(l10n.inventoryShownOfTotal(3, 1500)), findsOneWidget);
    // And the products chip carries the catalog total.
    expect(find.text('1500'), findsOneWidget);
  });

  testWidgets('no notice when the list is the whole catalog', (tester) async {
    await pump(tester, items: [_item('1', 'شاي')], total: 1);
    expect(find.textContaining('من أصل'), findsNothing);
    expect(find.text('1'), findsWidgets);
  });

  testWidgets('an unreadable total is shown, not swallowed', (tester) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة')],
      total: null,
    );
    expect(find.text(l10n.inventoryTotalUnavailable(2)), findsOneWidget);
  });

  testWidgets('the toolbar refresh re-reads the total as well as the list', (
    tester,
  ) async {
    var listReads = 0;
    var totalReads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
          merchantStockProvider.overrideWith((ref, id) async {
            listReads++;
            return [_item('1', 'شاي')];
          }),
          merchantStockTotalProvider.overrideWith((ref, id) async {
            totalReads++;
            return 1;
          }),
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
    expect(listReads, 1);
    expect(totalReads, 1);
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pump();
    await tester.pump();
    // The list and the count are two providers; the notice compares them, so
    // a refresh that re-reads only one can print a stale "shown of total".
    expect(listReads, 2);
    expect(totalReads, 2);
  });

  testWidgets('a total below the loaded rows is unavailable, not a number', (
    tester,
  ) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة'), _item('3', 'سكر')],
      total: 0,
    );
    expect(find.text(l10n.inventoryTotalUnavailable(3)), findsOneWidget);
    expect(find.text(l10n.inventoryShownOfTotal(3, 0)), findsNothing);
  });

  testWidgets('while a query is up the chips go quiet and the notice stays', (
    tester,
  ) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة'), _item('3', 'سكر')],
      total: 1500,
    );
    expect(find.text('1500'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'قهو');
    await tester.pump();
    // The chip describes the catalog, so it goes; the notice is the only
    // thing that explains why a product may be missing, so it stays, and it
    // now states the search's reach instead of the page's size.
    expect(find.text('1500'), findsNothing);
    expect(find.text(l10n.inventorySearchScope(3, 1500)), findsOneWidget);
    expect(find.text(l10n.inventoryShownOfTotal(3, 1500)), findsNothing);
  });

  testWidgets('the notice switches sentence with the query and switches back', (
    tester,
  ) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة'), _item('3', 'سكر')],
      total: 1500,
    );
    // No query: the page against the catalog, with the sort named.
    expect(find.text(l10n.inventoryShownOfTotal(3, 1500)), findsOneWidget);
    expect(find.text(l10n.inventorySearchScope(3, 1500)), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'قهو');
    await tester.pump();
    // Query up: the search's reach, no sort clause, and the page sentence
    // that a merchant reads as "you have four" is gone.
    expect(find.text(l10n.inventorySearchScope(3, 1500)), findsOneWidget);
    expect(find.text(l10n.inventoryShownOfTotal(3, 1500)), findsNothing);

    await tester.tap(find.byTooltip(l10n.clear));
    await tester.pump();
    // Cleared: the original sentence comes back unchanged.
    expect(find.text(l10n.inventoryShownOfTotal(3, 1500)), findsOneWidget);
    expect(find.text(l10n.inventorySearchScope(3, 1500)), findsNothing);
  });

  testWidgets('with no readable total, the search statement claims no total', (
    tester,
  ) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة')],
      total: null,
    );
    await tester.enterText(find.byType(TextField).first, 'قهو');
    await tester.pump();
    expect(find.text(l10n.inventorySearchScopeUnknown), findsOneWidget);
    expect(find.text(l10n.inventoryTotalUnavailable(2)), findsNothing);
    // No claim about a catalog it could not read.
    expect(find.textContaining('من أصل'), findsNothing);
  });

  testWidgets('search narrows the list by name', (tester) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة'), _item('3', 'سكر')],
      total: 3,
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
      total: 2,
    );
    await tester.enterText(find.byType(TextField).first, '6221002');
    await tester.pump();
    expect(find.text('قهوة'), findsOneWidget);
    expect(find.text('شاي'), findsNothing);
  });

  testWidgets('clearing the field brings the whole list back', (tester) async {
    await pump(
      tester,
      items: [_item('1', 'شاي'), _item('2', 'قهوة')],
      total: 2,
    );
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

  testWidgets(
    'a query that matches nothing says so, and says where it looked',
    (tester) async {
      await pump(tester, items: [_item('1', 'شاي')], total: 1);
      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.pump();
      expect(find.text('شاي'), findsNothing);
      expect(find.text(l10n.inventoryNoSearchResults), findsOneWidget);
    },
  );
}
