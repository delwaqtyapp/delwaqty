import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/provider/merchant/domain/catalog_change.dart';

void main() {
  test('a delete refreshes the product list and the stock board', () async {
    final calls = <String>[];
    await deleteProductThenRefresh(
      delete: () async => calls.add('delete'),
      refreshProducts: () => calls.add('products'),
      catalogChanged: () => calls.add('board'),
    );
    expect(calls, ['delete', 'products', 'board']);
  });

  test('a failed delete refreshes nothing', () async {
    final calls = <String>[];
    await expectLater(
      deleteProductThenRefresh(
        delete: () async => throw StateError('rls refused'),
        refreshProducts: () => calls.add('products'),
        catalogChanged: () => calls.add('board'),
      ),
      throwsStateError,
    );
    expect(calls, isEmpty);
  });
}
