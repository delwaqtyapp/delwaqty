import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_inventory_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';

MerchantStockItem _item(String id, String name, {int stock = 5}) =>
    MerchantStockItem(
      productId: id,
      productName: name,
      price: 10,
      isAvailable: true,
      stockQuantity: stock,
      reservedQuantity: 0,
      lowStockThreshold: 2,
      isInStock: stock > 0,
    );

/// The pager, without a client: it hands back the rows the test prepared.
class _FakePager implements StockPager {
  _FakePager(this.next);

  final List<MerchantStockItem> next;
  int calls = 0;
  int lastOffset = -1;

  @override
  Future<List<MerchantStockItem>> nextPage(
    String merchantId, {
    required int offset,
    String query = '',
  }) async {
    calls++;
    lastOffset = offset;
    return next;
  }
}

void main() {
  final l10n = AppLocalizationsAr();

  group('stockPageFromPayload', () {
    test('reads the rows and the count the server reported', () {
      final page = stockPageFromPayload({
        'items': [
          {
            'id': '1',
            'name': 'شاي',
            'price': 10,
            'is_available': true,
            'total': 5,
            'reorder_level': 2,
          },
        ],
        'total': 2431,
      });

      expect(page.items, hasLength(1));
      expect(page.items.first.productName, 'شاي');
      expect(page.total, 2431);
      expect(page.hasMore, isTrue);
    });

    test('the whole-shop counters are read when the payload carries them', () {
      final page = stockPageFromPayload({
        'items': const [],
        'total': 900,
        'low_stock_count': 17,
        'out_of_stock_count': 42,
      });

      expect(page.lowStockCount, 17);
      expect(page.outOfStockCount, 42);
    });

    test('a payload without counters reports none, not zero', () {
      final page = stockPageFromPayload({'items': const [], 'total': 900});

      expect(page.lowStockCount, isNull);
      expect(page.outOfStockCount, isNull);
    });

    test('a page holding every matching row has nothing more behind it', () {
      final page = stockPageFromPayload({'items': const [], 'total': 0});
      expect(page.total, 0);
      expect(page.hasMore, isFalse);
    });

    test('a payload without a total falls back to the rows it carried', () {
      final page = stockPageFromPayload({'items': const []});
      expect(page.total, 0);
      expect(page.hasMore, isFalse);
    });
  });

  Future<void> pump(
    WidgetTester tester, {
    required bool paged,
    required MerchantStockPage page,
    List<MerchantStockItem> board = const [],
    StockPager? pager,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
          merchantInventoryPageAvailableProvider.overrideWith(
            (ref) async => paged,
          ),
          merchantStockProvider.overrideWith((ref, id) async => board),
          // Only the paged path is stubbed: the fallback case has to run the real
          // provider so the board branch is what is being tested.
          if (paged)
            merchantStockPageProvider.overrideWith((ref, arg) async => page),
          if (pager != null) stockPagerProvider.overrideWithValue(pager),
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

  testWidgets('a short page offers the next one and appends it', (
    tester,
  ) async {
    final pager = _FakePager([_item('3', 'سكر'), _item('4', 'ملح')]);
    await pump(
      tester,
      paged: true,
      page: MerchantStockPage(
        items: [_item('1', 'شاي'), _item('2', 'قهوة')],
        total: 4,
      ),
      pager: pager,
    );

    expect(find.text('شاي'), findsOneWidget);
    expect(find.text(l10n.loadMore), findsOneWidget);

    await tester.tap(find.text(l10n.loadMore));
    await tester.pump();
    await tester.pump();

    expect(pager.calls, 1);
    expect(
      pager.lastOffset,
      2,
      reason: 'the next page starts after the rows held',
    );
    expect(find.text('سكر'), findsOneWidget);
    // The fourth row sits below the fold, so the list has to be scrolled for it:
    // proof that the rows are in the list rather than only in the state.
    await tester.scrollUntilVisible(
      find.text('ملح'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('ملح'), findsOneWidget);
    expect(
      find.text(l10n.loadMore),
      findsNothing,
      reason: 'the whole set is loaded, so there is nothing more to offer',
    );
  });

  testWidgets('server counters are shown even while the list is short', (
    tester,
  ) async {
    await pump(
      tester,
      paged: true,
      // Built from a payload on purpose: the counters have to travel from the server
      // response to the chip, so the test starts where the response does.
      page: stockPageFromPayload({
        'items': [
          {
            'id': '1',
            'name': 'شاي',
            'price': 10,
            'is_available': true,
            'total': 0,
            'reorder_level': 2,
          },
          {
            'id': '2',
            'name': 'قهوة',
            'price': 10,
            'is_available': true,
            'total': 5,
            'reorder_level': 2,
          },
        ],
        'total': 900,
        'low_stock_count': 17,
        'out_of_stock_count': 42,
      }),
      pager: _FakePager(const []),
    );

    expect(find.text('17'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(
      find.text('1'),
      findsNothing,
      reason: "the one out-of-stock row on this page is not the shop's count",
    );
  });

  testWidgets('without counters a short list shows no low or out chips', (
    tester,
  ) async {
    await pump(
      tester,
      paged: true,
      page: MerchantStockPage(
        items: [_item('1', 'شاي', stock: 0), _item('2', 'قهوة')],
        total: 900,
      ),
      pager: _FakePager(const []),
    );

    expect(
      find.text(l10n.lowStock),
      findsNothing,
      reason: 'a count over 2 of 900 rows is not the shop\'s low-stock count',
    );
    expect(find.text(l10n.outOfStock), findsNothing);
    expect(
      find.text('900'),
      findsOneWidget,
      reason: 'the true total is still shown',
    );
  });

  testWidgets('a complete page shows the counters and no load-more', (
    tester,
  ) async {
    await pump(
      tester,
      paged: true,
      page: MerchantStockPage(
        items: [_item('1', 'شاي', stock: 0), _item('2', 'قهوة')],
        total: 2,
      ),
    );

    expect(find.text(l10n.lowStock), findsOneWidget);
    expect(find.text(l10n.outOfStock), findsOneWidget);
    expect(find.text(l10n.loadMore), findsNothing);
  });

  testWidgets('with the board as the source there is nothing to load', (
    tester,
  ) async {
    await pump(
      tester,
      paged: false,
      page: const MerchantStockPage(items: [], total: 0),
      board: [_item('1', 'شاي'), _item('2', 'قهوة')],
    );

    expect(find.text('شاي'), findsOneWidget);
    expect(
      find.text(l10n.loadMore),
      findsNothing,
      reason: 'the board returns every row it has, so a pager would be a lie',
    );
  });
}
