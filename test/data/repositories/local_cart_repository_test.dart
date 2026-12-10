import 'package:delwaqty/data/repositories/local_cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:flutter/foundation.dart';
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

  test(
    'cart carries the merchant delivery fee: 90 + 15 = 105, not 90',
    () async {
      SharedPreferences.setMockInitialValues({});
      // The merchant's real fee (merchants_public.delivery_fee, the same
      // value the checkout reads): injected here because the test has no
      // Supabase; in production the repository reads the row itself.
      final repo = LocalCartRepository(
        userId: 'u1',
        deliveryFeeReader: (String _) async => 15.0,
      );
      final carts = await repo.addToCart(
        merchantId: 'pilot',
        merchantName: 'Pilot Restaurant - Mo3tamadia',
        item: const CartItem(
          id: 'koshari-large',
          productId: 'koshari',
          productName: 'Koshari large',
          quantity: 2,
          unitPrice: 45,
          totalPrice: 90,
        ),
      );

      final cart = carts.single;
      // The probe: the cart carries the fee, and the cart total is the
      // checkout total (subtotal 90 + fee 15), not the bare subtotal.
      expect(cart.deliveryFee, 15);
      expect(cart.subtotal, 90);
      expect(cart.total, 105);
    },
  );

  test('merchant fee change is caught on the next add: 15 -> 20', () async {
    SharedPreferences.setMockInitialValues({});
    // The merchant changes their fee between adds: the reader returns
    // 15 the first time and 20 the second. A cart that only reads
    // when its stored fee is 0 would keep 15 forever, and the
    // "matches checkout" claim would hold only until the fee moves.
    var calls = 0;
    final repo = LocalCartRepository(
      userId: 'u1',
      deliveryFeeReader: (String _) async {
        calls++;
        return calls == 1 ? 15.0 : 20.0;
      },
    );
    var carts = await repo.addToCart(
      merchantId: 'pilot',
      merchantName: 'Pilot Restaurant - Mo3tamadia',
      item: const CartItem(
        id: 'koshari-large',
        productId: 'koshari',
        productName: 'Koshari large',
        quantity: 2,
        unitPrice: 45,
        totalPrice: 90,
      ),
    );
    expect(carts.single.deliveryFee, 15);
    expect(carts.single.subtotal, 90);
    expect(carts.single.total, 105);

    carts = await repo.addToCart(
      merchantId: 'pilot',
      merchantName: 'Pilot Restaurant - Mo3tamadia',
      item: const CartItem(
        id: 'orange-juice',
        productId: 'juice',
        productName: 'Orange juice',
        quantity: 1,
        unitPrice: 10,
        totalPrice: 10,
      ),
    );
    // The re-read caught the change: subtotal 100 + fee 20 = 120,
    // not 100 + 15 = 115.
    expect(carts.single.deliveryFee, 20);
    expect(carts.single.subtotal, 100);
    expect(carts.single.total, 120);
  });

  test('delivery-fee read failure is logged, not swallowed', () async {
    SharedPreferences.setMockInitialValues({});
    final messages = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) messages.add(message);
    };
    addTearDown(() => debugPrint = originalDebugPrint);

    // No injected reader: the default reader hits Supabase, which is
    // not initialised in this test, so the read fails. The fee stays
    // 0 — but the failure must be logged, not swallowed.
    final repo = LocalCartRepository(userId: 'u1');
    final carts = await repo.addToCart(
      merchantId: 'pilot',
      merchantName: 'Pilot Restaurant - Mo3tamadia',
      item: const CartItem(
        id: 'koshari-large',
        productId: 'koshari',
        productName: 'Koshari large',
        quantity: 2,
        unitPrice: 45,
        totalPrice: 90,
      ),
    );

    expect(carts.single.deliveryFee, 0);
    expect(
      messages.any((m) => m.contains('delivery-fee') && m.contains('failed')),
      isTrue,
      reason: 'a failed fee read must be logged, not swallowed',
    );
  });
}
