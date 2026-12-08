import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:postgrest/postgrest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

class _RpcClient extends Fake implements SupabaseClient {
  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) => _CompletedRpc<T>();
}

class _CompletedRpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => Future<T>.value(null as T).then(onValue, onError: onError);
}

void main() {
  late int totalReads;
  late ProviderContainer container;

  setUp(() {
    totalReads = 0;
    container = ProviderContainer(
      overrides: [
        supabaseClientProvider.overrideWithValue(_RpcClient()),
        merchantStockProvider.overrideWith((ref, id) async => const []),
        merchantStockTotalProvider.overrideWith((ref, id) async {
          totalReads++;
          return totalReads;
        }),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<int?> readTotal() =>
      container.read(merchantStockTotalProvider('m1').future);

  test('a product created or deleted makes the total move', () async {
    expect(await readTotal(), 1);
    container.read(stockNotifierProvider).catalogChanged();
    expect(await readTotal(), 2);
    expect(totalReads, 2);
  });

  test('a stock adjustment does not re-read the total', () async {
    expect(await readTotal(), 1);
    final notifier = container.read(stockNotifierProvider);
    await notifier.adjustBy(
      merchantId: 'm1',
      productId: 'p1',
      delta: -1,
      currentQuantity: 5,
      lowStockThreshold: 2,
    );
    await notifier.setStock(
      merchantId: 'm1',
      productId: 'p1',
      quantity: 9,
      lowStockThreshold: 2,
    );
    expect(await readTotal(), 1);
    expect(totalReads, 1);
  });
}
