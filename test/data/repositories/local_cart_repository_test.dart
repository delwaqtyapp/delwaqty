import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/data/repositories/local_cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CodeRabbit item 1 (review 6207008813): the cart line total goes stale
/// when the quantity changes. The cart page shows the stored
/// `CartItem.totalPrice` beside the quantity stepper, while the subtotal
/// is recomputed from `unitPrice * quantity` — so after 1 -> 2 on a
/// 50 EGP item the line reads 50 EGP beside quantity 2 while the
/// subtotal reads 100 EGP. The customer pays cash against the line they
/// read, so the line must be repriced with the quantity.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'quantity change reprices the line: 50 EGP x2 shows 100, not 50',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repo = LocalCartRepository(userId: 'u1');
      await repo.addToCart(
        merchantId: 'm1',
        merchantName: 'Store One',
        item: const CartItem(
          id: 'i1',
          productId: 'p1',
          productName: 'Item',
          quantity: 1,
          unitPrice: 50,
          totalPrice: 50,
        ),
      );

      final carts = await repo.updateCartItem(cartItemId: 'i1', quantity: 2);

      final cart = carts.single;
      final line = cart.items.single;
      expect(line.quantity, 2);
      expect(cart.subtotal, 100);
      // The line the customer reads beside quantity 2.
      expect(line.totalPrice, 100);
    },
  );

  test(
    'adding the same product twice merges at the repriced line total',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repo = LocalCartRepository(userId: 'u1');
      const item = CartItem(
        id: 'i1',
        productId: 'p1',
        productName: 'Item',
        quantity: 1,
        unitPrice: 50,
        totalPrice: 50,
      );
      await repo.addToCart(
        merchantId: 'm1',
        merchantName: 'Store One',
        item: item,
      );
      final carts = await repo.addToCart(
        merchantId: 'm1',
        merchantName: 'Store One',
        item: item,
      );

      final line = carts.single.items.single;
      expect(line.quantity, 2);
      expect(line.totalPrice, 100);
      expect(carts.single.subtotal, 100);
    },
  );

  _moneyRuleTests();
}

/// Cart money is integer piastres.
///
/// The repository used to compute the total in four places, over `double`,
/// with no rounding rule and no clamp: a 10% coupon on a 33.35 cart
/// subtracted 3.335 and printed 30.02, where the server rounds the discount
/// to 3.34 and charges 30.01. These tests hold the piastre, not the decimal:
/// every stored amount is a whole number of piastres, the total is the sum of
/// its parts to the piastre, and no discount can take the total below zero.
void _moneyRuleTests() {
  int piastres(double pounds) => (pounds * 100).round();

  void expectWholePiastres(double pounds, String what) {
    expect(
      (pounds * 100 - piastres(pounds)).abs(),
      lessThan(1e-6),
      reason:
          '$what is not a whole number of piastres: '
          '${pounds.toStringAsFixed(20)}',
    );
  }

  CartItem line(String id, double unitPrice, {int quantity = 1}) => CartItem(
    id: id,
    productId: 'p$id',
    productName: 'Item $id',
    quantity: quantity,
    unitPrice: unitPrice,
  );

  test(
    'a coupon with no discount of its own drops the one before it',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repo = LocalCartRepository(userId: 'u1');
      await repo.addToCart(
        merchantId: 'm1',
        merchantName: 'Store One',
        item: line('i1', 100),
      );
      await repo.applyCoupon('m1', 'TEN', discount: 10);

      final carts = await repo.applyCoupon('m1', 'FREE_DELIVERY');

      final cart = carts.single;
      expect(cart.couponCode, 'FREE_DELIVERY');
      // The code on screen no longer earns the 10, so the cart may not keep it.
      expect(cart.discount, 0);
      expect(cart.total, 100);
    },
  );

  test('a discount larger than the cart is clamped, and the total never '
      'goes below zero', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: line('i1', 10),
    );

    // The till clamps the same shape server-side at
    // LEAST(GREATEST(discount, 0), unit * qty): the app may not show a
    // discount, or a total, the server will not honour.
    final carts = await repo.applyCoupon('m1', 'BIG', discount: 15);

    final cart = carts.single;
    expect(cart.subtotal, 10);
    expect(cart.discount, 10);
    expect(cart.total, 0);
  });

  test('a negative discount is not a discount', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: line('i1', 10),
    );

    final carts = await repo.applyCoupon('m1', 'ODD', discount: -4.5);

    expect(carts.single.discount, 0);
    expect(carts.single.total, 10);
  });

  test('a 10% coupon on a 33.35 cart charges 30.01, the piastre the server '
      'charges, not 30.02', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: line('i1', 33.35),
    );

    // What the checkout page computes for a percentage coupon: 10% of the
    // subtotal, unrounded, because that is the coupon's own arithmetic.
    final carts = await repo.applyCoupon(
      'm1',
      'TEN',
      discount: 33.35 * (10 / 100),
    );

    final cart = carts.single;
    // The discount rounds to 3.34 like the server's round(x, 2), so the
    // total is 33.35 - 3.34.
    expect(cart.discount, 3.34);
    expect(cart.total, 30.01);
    expect(formatMoney(cart.total), '30.01');
  });

  test('every stored amount is a whole number of piastres and the total is '
      'the sum of its parts', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = LocalCartRepository(userId: 'u1');
    for (final (id, price) in [('a', 3.33), ('b', 3.33), ('c', 3.33)]) {
      await repo.addToCart(
        merchantId: 'm1',
        merchantName: 'Store One',
        item: line(id, price),
      );
    }
    final carts = await repo.applyCoupon('m1', 'ONE', discount: 1.11);

    final cart = carts.single;
    expectWholePiastres(cart.subtotal, 'subtotal');
    expectWholePiastres(cart.deliveryFee, 'delivery fee');
    expectWholePiastres(cart.discount, 'discount');
    expectWholePiastres(cart.total, 'total');
    for (final item in cart.items) {
      expectWholePiastres(item.totalPrice!, 'line ${item.id}');
    }

    final lineSum = cart.items.fold(
      0,
      (sum, i) => sum + piastres(i.totalPrice!),
    );
    expect(piastres(cart.subtotal), lineSum, reason: 'subtotal vs its lines');
    expect(
      piastres(cart.total),
      piastres(cart.subtotal) +
          piastres(cart.deliveryFee) -
          piastres(cart.discount),
      reason: 'total vs subtotal + fee - discount',
    );
  });

  test(
    'a reprice after a quantity change keeps the cart on the piastre',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repo = LocalCartRepository(userId: 'u1');
      await repo.addToCart(
        merchantId: 'm1',
        merchantName: 'Store One',
        item: line('i1', 3.33, quantity: 3),
      );
      await repo.applyCoupon('m1', 'TEN', discount: 1.00);

      final carts = await repo.updateCartItem(cartItemId: 'i1', quantity: 7);

      final cart = carts.single;
      expect(cart.items.single.totalPrice, 23.31);
      expect(cart.subtotal, 23.31);
      expect(cart.discount, 1);
      expect(cart.total, 22.31);
      expectWholePiastres(cart.total, 'total after reprice');
    },
  );
}
