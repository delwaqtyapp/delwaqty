import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';

/// The cart is one [Cart] per merchant (672, multi-store cart): with the
/// platform flag on and only delivery stores involved, adding from another
/// store keeps the existing cart instead of wiping it. Every mutation
/// returns the full resulting list, in store order, which is exactly the
/// notifier state.
abstract interface class CartRepository {
  Future<List<Cart>> getCarts();

  /// Adds [item] to [merchantId]'s cart. With [keepOtherMerchants] false
  /// (the default) every other merchant's cart is dropped: the historical
  /// single-merchant behavior, and what every unguarded add keeps. The
  /// conflict guard passes true only when the multi-store flag is on and
  /// every store involved is a delivery store.
  Future<List<Cart>> addToCart({
    required String merchantId,
    required String merchantName,
    required CartItem item,
    bool keepOtherMerchants = false,
  });

  Future<List<Cart>> updateCartItem({
    required String cartItemId,
    required int quantity,
  });

  Future<List<Cart>> removeFromCart({required String cartItemId});

  /// Clears one merchant's cart, or every cart when [merchantId] is null.
  Future<List<Cart>> clearCart({String? merchantId});

  Future<List<Cart>> applyCoupon(
    String merchantId,
    String couponCode, {
    double discount = 0,
  });

  Future<List<Cart>> removeCoupon(String merchantId);

  /// The checkout group id persisted with the carts (reviewer #1556): a
  /// multi-store checkout reuses it on retries, so the server's +5 EGP
  /// surcharge on every store after the first cannot be dodged by
  /// retrying after a partial failure. Null when no checkout is in
  /// flight. Dies with the carts: clearing every cart removes the whole
  /// payload, and a fully placed checkout clears it.
  Future<String?> getCheckoutGroupId();

  Future<void> setCheckoutGroupId(String? groupId);
}
