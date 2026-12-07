// The merchant app must not invent a stock figure or a low-stock threshold.
//
// `stock_quantity` and `low_stock_threshold` belong to the merchant. The seed
// that runs when his inventory list is empty used to write 50 and 5 for every
// product whose figure was missing, and the fallback path - taken when that
// write fails - used to show the same 50 and 5. A merchant who has counted
// nothing was told he had fifty of everything, and would sell against it.
import 'dart:convert';

import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockHttpClient extends Mock implements http.Client {}

/// One product the merchant created without a stock figure: `stock_quantity`
/// is null, which is exactly the row that used to become fifty.
Map<String, dynamic> _product() => {
  'id': 'p1',
  'name': 'Tea',
  'price': 12.5,
  'is_available': true,
  'image_url': null,
  'stock_quantity': null,
};

void main() {
  final sent = <http.Request>[];

  setUpAll(
    () => registerFallbackValue(http.Request('GET', Uri.parse('https://x'))),
  );

  setUp(sent.clear);

  ProviderContainer container({required int upsertStatus}) {
    final httpClient = _MockHttpClient();
    when(() => httpClient.send(any())).thenAnswer((invocation) async {
      final request = invocation.positionalArguments[0] as http.Request;
      sent.add(request);
      final path = request.url.path;
      final String body;
      final int status;
      if (request.method == 'GET') {
        // No inventory row yet: the seed path is what this exercises.
        body = '[]';
        status = 200;
      } else if (path.contains('/rpc/')) {
        body = jsonEncode([_product()]);
        status = 200;
      } else {
        status = upsertStatus;
        body = upsertStatus < 300
            ? '[]'
            : jsonEncode({'message': 'permission denied'});
      }
      return http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        status,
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

  test('the seed sends no threshold and no invented fifty', () async {
    final c = container(upsertStatus: 201);
    addTearDown(c.dispose);
    await c.read(merchantStockProvider('m1').future);

    final upsert = sent.firstWhere(
      (r) => r.method == 'POST' && r.url.path.endsWith('/product_inventory'),
    );
    final rows = jsonDecode(upsert.body) as List;
    final row = Map<String, dynamic>.from(rows.single as Map);

    expect(row['stock_quantity'], 0, reason: 'no figure recorded is not fifty');
    expect(
      row.containsKey('low_stock_threshold'),
      isFalse,
      reason: 'the app does not choose the merchant threshold',
    );
    expect(row['is_in_stock'], isFalse);
  });

  test('the fallback path reports not-counted, not fifty', () async {
    final c = container(upsertStatus: 500);
    addTearDown(c.dispose);
    final items = await c.read(merchantStockProvider('m1').future);

    expect(items, hasLength(1));
    expect(items.single.stockQuantity, 0);
    expect(items.single.lowStockThreshold, 0);
    expect(items.single.isInStock, isFalse);
    expect(items.single.isOutOfStock, isTrue);
  });
}
