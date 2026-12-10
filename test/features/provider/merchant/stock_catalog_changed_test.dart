import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_stock_providers.dart';

MerchantStockItem _item(String id, String name) => MerchantStockItem(
  productId: id,
  productName: name,
  price: 10,
  isAvailable: true,
  stockQuantity: 5,
  reservedQuantity: 0,
  lowStockThreshold: 2,
  isInStock: true,
);

void main() {
  // The board is the only source of the list and of every count on the
  // screen, so a page that creates or deletes a product and forgets
  // catalogChanged() leaves the list stale with nothing else to notice.
  late List<MerchantStockItem> server;
  late int reads;
  late ProviderContainer container;

  setUp(() {
    server = [_item('1', 'شاي')];
    reads = 0;
    container = ProviderContainer(
      overrides: [
        merchantStockProvider.overrideWith((ref, id) async {
          reads++;
          return List.of(server);
        }),
      ],
    );
    addTearDown(container.dispose);
    // Keep the provider alive between reads, as the mounted page does.
    container.listen(merchantStockProvider('m1'), (_, _) {});
  });

  Future<List<MerchantStockItem>> list() =>
      container.read(merchantStockProvider('m1').future);

  test('a created product shows up after catalogChanged()', () async {
    expect((await list()).map((i) => i.productId), ['1']);
    server.add(_item('2', 'قهوة'));
    // Without the call the cached list is what the page still shows.
    expect((await list()).length, 1);
    container.read(stockNotifierProvider).catalogChanged();
    expect((await list()).map((i) => i.productId), ['1', '2']);
    expect(reads, 2);
  });

  test('a deleted product is gone after catalogChanged()', () async {
    server.add(_item('2', 'قهوة'));
    container.invalidate(merchantStockProvider('m1'));
    expect((await list()).length, 2);
    server.removeWhere((i) => i.productId == '2');
    expect((await list()).length, 2);
    container.read(stockNotifierProvider).catalogChanged();
    expect((await list()).map((i) => i.productId), ['1']);
  });
}
