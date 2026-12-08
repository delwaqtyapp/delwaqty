import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/cart_repository.dart';

/// Single source of truth for the shopping cart.
///
/// This was a `StreamProvider` that yielded the cart exactly once and was
/// never invalidated, so the cart badge and the sticky "view cart" bar
/// stayed empty for the whole session even after items were added. Making
/// it an `AsyncNotifier` means every mutation goes through this class and
/// therefore refreshes every listener automatically.
///
/// The state is one cart per merchant (672, multi-store cart), in the order
/// the stores were first added; with the platform flag off the repository
/// keeps the historical behavior and the list never holds more than one.
class CartNotifier extends AsyncNotifier<List<Cart>> {
  CartRepository get _repo => ref.read(cartRepositoryProvider);

  @override
  Future<List<Cart>> build() => _repo.getCarts();

  Future<void> refresh() async {
    state = await AsyncValue.guard(_repo.getCarts);
  }

  /// [keepOtherMerchants] comes from the conflict guard's decision; every
  /// other path keeps the default (replace), the pre-multi-store behavior.
  Future<void> addToCart({
    required String merchantId,
    required String merchantName,
    required CartItem item,
    bool keepOtherMerchants = false,
  }) async {
    final carts = await _repo.addToCart(
      merchantId: merchantId,
      merchantName: merchantName,
      item: item,
      keepOtherMerchants: keepOtherMerchants,
    );
    state = AsyncValue.data(carts);
  }

  Future<void> updateQuantity({
    required String cartItemId,
    required int quantity,
  }) async {
    final carts = await _repo.updateCartItem(
      cartItemId: cartItemId,
      quantity: quantity,
    );
    state = AsyncValue.data(carts);
  }

  Future<void> removeItem(String cartItemId) async {
    final carts = await _repo.removeFromCart(cartItemId: cartItemId);
    state = AsyncValue.data(carts);
  }

  Future<void> clear({String? merchantId}) async {
    final carts = await _repo.clearCart(merchantId: merchantId);
    state = AsyncValue.data(carts);
  }

  Future<void> applyCoupon(
    String merchantId,
    String couponCode, {
    double discount = 0,
  }) async {
    final carts = await _repo.applyCoupon(
      merchantId,
      couponCode,
      discount: discount,
    );
    state = AsyncValue.data(carts);
  }

  Future<void> removeCoupon(String merchantId) async {
    final carts = await _repo.removeCoupon(merchantId);
    state = AsyncValue.data(carts);
  }

  /// The checkout group id persisted with the carts (reviewer #1556);
  /// see [CartRepository.getCheckoutGroupId].
  Future<String?> getCheckoutGroupId() => _repo.getCheckoutGroupId();

  Future<void> setCheckoutGroupId(String? groupId) =>
      _repo.setCheckoutGroupId(groupId);
}

final cartProvider = AsyncNotifierProvider<CartNotifier, List<Cart>>(
  CartNotifier.new,
);

/// 672: the platform flag for the multi-store cart (server RPC, the only
/// client-readable surface for it; platform_settings is admin-only). Fails
/// closed: any error keeps the historical single-merchant cart, and the
/// server enforces the same flag inside create_order regardless.
final multiStoreCartEnabledProvider = FutureProvider<bool>((ref) async {
  try {
    final r = await Supabase.instance.client.rpc('multi_store_cart_enabled');
    return r == true;
  } catch (_) {
    return false;
  }
});

/// The carts holding at least one item, in store order.
final activeCartsProvider = Provider<List<Cart>>((ref) {
  final carts = ref.watch(cartProvider).asData?.value;
  if (carts == null) return const [];
  return carts.where((c) => c.items.isNotEmpty).toList();
});

/// One merchant's cart, or null when the cart holds nothing from that
/// store (the sticky bar on the store page).
final cartForMerchantProvider = Provider.family<Cart?, String>((
  ref,
  merchantId,
) {
  for (final cart in ref.watch(activeCartsProvider)) {
    if (cart.merchantId == merchantId) return cart;
  }
  return null;
});

/// The checkout group id persisted with the carts (reviewer #1556). The
/// checkout summary mirrors the server's +5 EGP surcharge from it
/// (reviewer #1560): a lone remaining cart of a grouped checkout still
/// pays - and therefore shows - the +5. Checkout invalidates this after
/// every set/clear.
final persistedCheckoutGroupIdProvider = FutureProvider<String?>((ref) {
  // Watch the carts: every mutation recomputes this, including clearing
  // the carts elsewhere, which drops the persisted group with the last
  // cart. Without it a cached id would keep the +5 on the summary while
  // _placeOrder sends no group (reviewer #1564).
  ref.watch(cartProvider);
  return ref.read(cartProvider.notifier).getCheckoutGroupId();
});

/// Total line count across every store's cart (the badge).
final cartItemCountProvider = Provider<int>((ref) {
  var count = 0;
  for (final cart in ref.watch(activeCartsProvider)) {
    count += cart.items.length;
  }
  return count;
});

/// What the cart's merchant guards know about a shop: an answer, or an
/// explicit unknown.
///
/// A lookup that fails is an unknown, and unknown is never "open". Answering
/// open on a failure lets a customer place an order the shop cannot fulfil,
/// and nothing downstream can tell the failed lookup from a real one - the
/// order looks legitimate to every later check. Answering "we could not check
/// this shop" costs the customer a retry.
sealed class MerchantLookup<T> {
  const MerchantLookup();

  /// The answer, when there is one. `null` also covers a known absence.
  T? get valueOrNull => switch (this) {
    MerchantKnown<T>(:final value) => value,
    MerchantUnknown<T>() => null,
  };

  /// True when the lookup failed and we have no answer at all.
  bool get isUnknown => this is MerchantUnknown<T>;
}

final class MerchantKnown<T> extends MerchantLookup<T> {
  const MerchantKnown(this.value);

  final T value;
}

final class MerchantUnknown<T> extends MerchantLookup<T> {
  const MerchantUnknown();
}

/// Whether a merchant currently accepts orders (`merchants.is_open`).
///
/// Powers the closed-merchant guard on the add-to-cart surfaces: the server
/// already rejects orders from closed merchants (create_order), this keeps
/// customers from filling a cart they cannot check out. A failed lookup - or a
/// merchant the repository cannot find - is [MerchantUnknown], which is never
/// read as open; the surfaces render it as "could not confirm, retry".
final merchantOpenStatusProvider =
    FutureProvider.family<MerchantLookup<bool>, String>((
      ref,
      merchantId,
    ) async {
      try {
        final merchant = await ref
            .watch(merchantRepositoryProvider)
            .getMerchantById(merchantId);
        if (merchant == null) return const MerchantUnknown();
        return MerchantKnown(merchant.isOpenNow);
      } catch (_) {
        return const MerchantUnknown();
      }
    });

/// A cart merchant's minimum order (EGP), when the merchant sets one.
/// Powers the "add X more to reach the minimum" indicator in the cart; the
/// server still enforces the floor at order placement
/// (create_order -> BELOW_MIN_ORDER), this only surfaces it earlier.
final cartMerchantMinOrderProvider =
    FutureProvider.family<MerchantLookup<double?>, String>((
      ref,
      merchantId,
    ) async {
      try {
        final merchant = await ref
            .watch(merchantRepositoryProvider)
            .getMerchantById(merchantId);
        if (merchant == null) return const MerchantUnknown();
        return MerchantKnown(merchant.minimumOrder);
      } catch (_) {
        return const MerchantUnknown();
      }
    });

/// A cart merchant's estimated delivery time (minutes), when the merchant
/// sets one (merchants.delivery_time_min). The cart summary shows the
/// merchant's real time; 30-40 stays the fallback when it is null or zero.
final cartMerchantDeliveryMinutesProvider =
    FutureProvider.family<MerchantLookup<int?>, String>((
      ref,
      merchantId,
    ) async {
      try {
        final merchant = await ref
            .watch(merchantRepositoryProvider)
            .getMerchantById(merchantId);
        if (merchant == null) return const MerchantUnknown();
        return MerchantKnown(merchant.estimatedDeliveryMinutes);
      } catch (_) {
        return const MerchantUnknown();
      }
    });

/// Amount still missing to reach [minimumOrder], or `null` when there is no
/// minimum or the subtotal already covers it. Zero counts as "no minimum".
double? minOrderShortfall(double subtotal, double? minimumOrder) {
  if (minimumOrder == null || minimumOrder <= 0) return null;
  final remaining = minimumOrder - subtotal;
  return remaining > 0 ? remaining : null;
}
