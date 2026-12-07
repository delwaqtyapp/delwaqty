// The merchant app must not invent a stock figure, a low-stock threshold, or a
// write.
//
// Two defects shared one block. The seed that ran when the merchant's inventory
// list was empty wrote 50 and 5 for every product whose figure was missing, so
// a merchant who had counted nothing was told he had fifty of everything and
// would sell against it. And that seed was an upsert: `upsert(values,
// onConflict: 'product_id')` sends `Prefer: resolution=merge-duplicates`, which
// resolves to ON CONFLICT (product_id) DO UPDATE, so a stale empty read did not
// only create a row at zero - it wrote zero over a count the merchant had made
// by hand and reset reserved_quantity on the same row.
//
// The read is now the catalog with the inventory row attached by product_id,
// and it writes nothing at all.
import 'dart:convert';

import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_inventory_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockHttpClient extends Mock implements http.Client {}

/// One catalog row. `stock` is the denormalised mirror on `products`, which is
/// not the count.
Map<String, dynamic> _product(
  String id, {
  String? name,
  double price = 12.5,
  bool available = true,
  num? stock,
}) => {
  'id': id,
  'name': name ?? 'Product $id',
  'price': price,
  'is_available': available,
  'image_url': null,
  'stock_quantity': stock,
};

Map<String, dynamic> _inventory(
  String productId, {
  int stock = 0,
  int reserved = 0,
  int threshold = 10,
  bool inStock = true,
}) => {
  'product_id': productId,
  'stock_quantity': stock,
  'reserved_quantity': reserved,
  'low_stock_threshold': threshold,
  'is_in_stock': inStock,
};

Widget _wrapInApp(Widget child) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: const [Locale('en')],
  home: child,
);

void main() {
  final sent = <http.Request>[];

  setUpAll(
    () => registerFallbackValue(http.Request('GET', Uri.parse('https://x'))),
  );

  setUp(sent.clear);

  /// Answers the two reads this provider is allowed to make: the catalog RPC
  /// and the inventory page. Any other request is answered 200 with an empty
  /// body, so a write can never fail its way to a green test - it has to be
  /// caught by the assertions on `sent` instead.
  ProviderContainer container({
    required List<Map<String, dynamic>> catalog,
    required List<Map<String, dynamic>> inventory,
  }) {
    final httpClient = _MockHttpClient();
    when(() => httpClient.send(any())).thenAnswer((invocation) async {
      final request = invocation.positionalArguments[0] as http.Request;
      sent.add(request);
      final String body;
      if (request.url.path.endsWith('/rpc/get_my_products')) {
        body = jsonEncode(catalog);
      } else if (request.method == 'GET') {
        body = jsonEncode(inventory);
      } else {
        body = '[]';
      }
      return http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request,
      );
    });
    final client = SupabaseClient(
      'https://example.supabase.co',
      'anon-key',
      httpClient: httpClient,
    );
    return ProviderContainer(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
    );
  }

  /// Every request the provider made that was not a read of the catalog or of
  /// the inventory page.
  List<http.Request> writes() => sent
      .where(
        (r) =>
            r.method != 'GET' && !r.url.path.endsWith('/rpc/get_my_products'),
      )
      .toList();

  test('the read writes nothing at all', () async {
    // The catalog is not empty and the inventory page IS empty: this is the
    // exact state that used to reach the upsert.
    final c = container(catalog: [_product('p1')], inventory: []);
    addTearDown(c.dispose);
    await c.read(merchantStockProvider('m1').future);

    expect(
      writes(),
      isEmpty,
      reason:
          'a fallback that writes is the wrong instrument, and a fallback '
          'that writes and catches its own failure is two wrong instruments',
    );
    expect(
      sent.map((r) => r.url.path).where((p) => p.contains('product_inventory')),
      everyElement(isNotNull),
    );
    expect(
      sent.where((r) => r.url.path.endsWith('/rpc/get_my_products')).length,
      1,
      reason: 'the catalog is read once, through the definer RPC',
    );
  });

  test('a count the merchant made is read back, not overwritten', () async {
    final c = container(
      catalog: [_product('p1', name: 'Tea')],
      inventory: [_inventory('p1', stock: 40, reserved: 2, inStock: true)],
    );
    addTearDown(c.dispose);
    final items = await c.read(merchantStockProvider('m1').future);

    expect(items.single.stockQuantity, 40);
    expect(items.single.reservedQuantity, 2);
    expect(items.single.availableQuantity, 38);
    expect(writes(), isEmpty);
  });

  test('a product with no inventory row still gets a tile', () async {
    final c = container(
      catalog: [
        _product('p1', name: 'Tea'),
        _product('p2', name: 'Coffee'),
      ],
      inventory: [_inventory('p2', stock: 40, inStock: true)],
    );
    addTearDown(c.dispose);
    final items = await c.read(merchantStockProvider('m1').future);

    expect(items, hasLength(2), reason: 'the catalog is the list');
    final tea = items.firstWhere((i) => i.productId == 'p1');
    expect(tea.productName, 'Tea');
    expect(tea.stockQuantity, 0, reason: 'not counted is not a figure');
    expect(tea.isInStock, isFalse);
    expect(tea.isOutOfStock, isTrue);
    expect(tea.isLowStock, isFalse, reason: 'uncounted is not running low');
    expect(items.firstWhere((i) => i.productId == 'p2').stockQuantity, 40);
  });

  test(
    'the count comes from the ledger row, not the products mirror',
    () async {
      final c = container(catalog: [_product('p1', stock: 40)], inventory: []);
      addTearDown(c.dispose);
      final items = await c.read(merchantStockProvider('m1').future);

      expect(
        items.single.stockQuantity,
        0,
        reason: 'the ledger row is the only count; the mirror is not a source',
      );
    },
  );

  test(
    'the order stays stock-ascending and keeps catalog order for ties',
    () async {
      // Catalog order is the RPC's created_at DESC. b and c tie on five.
      final c = container(
        catalog: [
          _product('a', name: 'A'),
          _product('b', name: 'B'),
          _product('c', name: 'C'),
          _product('d', name: 'D'),
        ],
        inventory: [
          _inventory('b', stock: 5),
          _inventory('c', stock: 5),
          _inventory('d', stock: 1),
        ],
      );
      addTearDown(c.dispose);
      final items = await c.read(merchantStockProvider('m1').future);

      expect(
        items.map((i) => i.productId).toList(),
        ['a', 'd', 'b', 'c'],
        reason:
            'the server ordered by stock_quantity ascending; that order moved '
            'to the client unchanged, and equal counts keep the catalog order',
      );
    },
  );

  testWidgets('an uncounted product can be counted from its tile', (
    tester,
  ) async {
    const item = MerchantStockItem(
      productId: 'p1',
      productName: 'Tea',
      price: 12.5,
      isAvailable: true,
      stockQuantity: 0,
      reservedQuantity: 0,
      lowStockThreshold: 10,
      isInStock: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
          merchantStockProvider('m1').overrideWith((ref) => const [item]),
        ],
        child: _wrapInApp(const MerchantInventoryPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tea'), findsOneWidget);

    // The harm was a merchant with nothing to tap: a tile that renders but
    // cannot be entered would pass a weaker assertion and fail the person.
    final edit = find.byIcon(Icons.edit_outlined);
    expect(edit, findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(of: edit, matching: find.byType(IconButton)),
          )
          .onPressed,
      isNotNull,
      reason: 'the exact-count control is enabled for an uncounted product',
    );

    await tester.tap(edit);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.widgetWithText(TextField, '0'),
      findsOneWidget,
      reason: 'the editor opens prefilled with the not-counted figure',
    );
  });
}
