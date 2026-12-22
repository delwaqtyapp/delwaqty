import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_inventory_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row({
  required String id,
  required int total,
  String? stockState,
  bool? needsOrder,
}) => {
  'id': id,
  'name': id,
  'price': 10,
  'is_available': true,
  'total': total,
  if (stockState != null) 'stock_state': stockState,
  if (needsOrder != null) 'needs_order': needsOrder,
};

MerchantStockBoard _board(List<Map<String, dynamic>> items) =>
    MerchantStockBoard.fromBoard({'ok': true, 'items': items});

Future<void> _pumpChips(WidgetTester tester, MerchantStockBoard board) async {
  tester.view.physicalSize = const Size(320 * 2, 640 * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: Scaffold(body: InventorySummaryChips(board: board)),
      ),
    ),
  );
}

void main() {
  group('the chips count the two fields the board sends', () {
    testWidgets('out from stock_state, low from needs_order, out winning', (
      tester,
    ) async {
      final board = _board([
        // Both flags: the board calls it empty and also flags an order. Out
        // wins, so this row is counted once.
        _row(id: 'gone', total: 0, stockState: 'empty', needsOrder: true),
        _row(id: 'low1', total: 2, stockState: 'ok', needsOrder: true),
        _row(id: 'low2', total: 1, stockState: 'ok', needsOrder: true),
        _row(id: 'fine', total: 40, stockState: 'ok', needsOrder: false),
      ]);
      expect(board.outOfStockCount, 1);
      expect(board.lowCount, 2);

      await _pumpChips(tester, board);

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      expect(find.text(l10n.outOfStock), findsOneWidget);
      expect(find.text(l10n.lowStock), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a field the board did not send is a chip it does not show', (
      tester,
    ) async {
      final board = _board([
        {'id': 'bare', 'name': 'bare', 'price': 1, 'total': 0},
      ]);
      expect(board.namesStockState, isFalse);
      expect(board.namesNeedsOrder, isFalse);

      await _pumpChips(tester, board);

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      expect(find.text(l10n.lowStock), findsNothing);
      expect(find.text(l10n.outOfStock), findsNothing);
      expect(find.text(l10n.products), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('a row reads the board verdict', () {
    test('expired_only is out of stock with stock on the shelf', () {
      final row = _board([
        _row(id: 'a', total: 5, stockState: 'expired_only', needsOrder: true),
      ]).items.single;
      expect(row.stockQuantity, 5);
      expect(row.isOutOfStock, isTrue);
      expect(row.isLowStock, isFalse);
    });

    test(
      'a flagged row that is not out is low, an unflagged one is neither',
      () {
        final board = _board([
          _row(id: 'low', total: 2, stockState: 'ok', needsOrder: true),
          _row(id: 'fine', total: 40, stockState: 'ok', needsOrder: false),
        ]);
        expect(board.items.first.isLowStock, isTrue);
        expect(board.items.last.isLowStock, isFalse);
        expect(board.items.last.isOutOfStock, isFalse);
      },
    );

    test('a row the board says nothing about claims nothing', () {
      final row = _board([
        {'id': 'bare', 'name': 'bare', 'price': 1, 'total': 0},
      ]).items.single;
      expect(row.stockState, isNull);
      expect(row.needsOrder, isNull);
      expect(row.isOutOfStock, isFalse);
      expect(row.isLowStock, isFalse);
    });
  });
}
