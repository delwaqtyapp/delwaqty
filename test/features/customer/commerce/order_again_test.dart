import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/presentation/order_again.dart';
import 'package:delwaqty/data/repositories/local_cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Product _p(
  String id, {
  double price = 10,
  bool available = true,
  List<ProductVariant> variants = const [],
}) => Product(
  id: id,
  merchantId: 'm',
  categoryId: 'c',
  name: 'P$id',
  price: price,
  isAvailable: available,
  variants: variants,
  createdAt: DateTime(2026),
);

OrderItem _l(String id, int q, {String? variant}) => OrderItem(
  productId: id,
  productName: 'old',
  variantName: variant,
  quantity: q,
  unitPrice: 1,
  totalPrice: q.toDouble(),
);

void main() {
  test('uses current price and skips gone or unavailable products', () {
    var n = 0;
    final plan = planOrderAgain(
      lines: [_l('a', 2), _l('b', 1), _l('c', 1), _l('d', 1)],
      products: {
        'a': _p('a', price: 25),
        'b': _p('b', available: false),
        'c': null,
      },
      newId: () => 'id${n++}',
    );
    expect(plan.items.length, 1);
    expect(plan.items.single.unitPrice, 25);
    expect(plan.items.single.totalPrice, 50);
    expect(plan.items.single.quantity, 2);
    expect(plan.skipped, 3);
  });

  test('matches variants by name and skips missing or unavailable ones', () {
    var n = 0;
    final product = _p(
      'a',
      variants: [
        const ProductVariant(
          id: 'v1',
          productId: 'a',
          name: 'Large',
          price: 40,
        ),
        const ProductVariant(
          id: 'v2',
          productId: 'a',
          name: 'Small',
          price: 20,
          isAvailable: false,
        ),
      ],
    );
    final plan = planOrderAgain(
      lines: [
        _l('a', 1, variant: 'Large'),
        _l('a', 1, variant: 'Small'),
        _l('a', 1, variant: 'Gone'),
      ],
      products: {'a': product},
      newId: () => 'id${n++}',
    );
    expect(plan.items.length, 1);
    expect(plan.items.single.variantName, 'Large');
    expect(plan.items.single.unitPrice, 40);
    expect(plan.skipped, 2);
  });

  test('needsChoice products are left out and counted', () {
    var n = 0;
    final plan = planOrderAgain(
      lines: [_l('a', 1), _l('b', 1)],
      products: {'a': _p('a'), 'b': _p('b')},
      newId: () => 'id${n++}',
      needsChoice: {'b'},
    );
    expect(plan.items.map((i) => i.productId), ['a']);
    expect(plan.skipped, 1);
  });

  test(
    'a line with a variant name is skipped when variants are not loaded',
    () {
      var n = 0;
      final plan = planOrderAgain(
        lines: [_l('a', 1, variant: 'Large')],
        products: {'a': _p('a')},
        newId: () => 'id${n++}',
      );
      expect(plan.items, isEmpty);
      expect(plan.skipped, 1);
    },
  );

  test(
    'real cart repository: merging reprices the line to the current price',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repo = LocalCartRepository(userId: 'u1');
      CartItem item(String id, double price, int q) => CartItem(
        id: id,
        productId: 'a',
        productName: 'Pa',
        quantity: q,
        unitPrice: price,
        totalPrice: price * q,
      );
      await repo.addToCart(
        merchantId: 'm',
        merchantName: 'M',
        item: item('c1', 10, 2),
      );
      final carts = await repo.addToCart(
        merchantId: 'm',
        merchantName: 'M',
        item: item('c2', 25, 1),
      );
      final cart = carts.single;
      expect(cart.items.length, 1);
      expect(cart.items.single.quantity, 3);
      expect(cart.items.single.unitPrice, 25);
      expect(cart.items.single.totalPrice, 75);
      expect(cart.subtotal, 75);
    },
  );
}
