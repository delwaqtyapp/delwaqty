import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/cart_repository.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';

final localCartRepositoryProvider = Provider<LocalCartRepository>((ref) {
  // Namespace the persisted cart per account (reviewer #41): a shared
  // 'local_cart' key leaked one account's cart into the next login on the
  // same device. Watching authState recreates the repository on account
  // change, so the in-memory cache can never straddle two users.
  final auth = ref.watch(authStateProvider);
  final userId = auth is AuthAuthenticated ? auth.user.id : 'guest';
  return LocalCartRepository(userId: userId);
});

class LocalCartRepository implements CartRepository {
  LocalCartRepository({required String userId})
    : _cartKey = 'local_cart_$userId';

  final String _cartKey;

  SharedPreferences? _prefs;

  Future<SharedPreferences> get _getPrefs async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  /// One cart per merchant, in the order the stores were first added. That
  /// order is the checkout order too: the first store pays no surcharge,
  /// every later store carries the server-computed +5 (672).
  List<Cart>? _carts;

  /// The checkout group id persisted with the carts (reviewer #1556); see
  /// the interface contract. Loaded alongside the carts, written on every
  /// save, gone when the last cart goes.
  String? _checkoutGroupId;

  @override
  Future<String?> getCheckoutGroupId() async {
    await getCarts();
    return _checkoutGroupId;
  }

  @override
  Future<void> setCheckoutGroupId(String? groupId) async {
    await getCarts();
    _checkoutGroupId = groupId;
    await _saveCarts();
  }

  @override
  Future<List<Cart>> getCarts() async {
    if (_carts != null) return List.unmodifiable(_carts!);
    try {
      final prefs = await _getPrefs;
      final json = prefs.getString(_cartKey);
      if (json == null) {
        _carts = [];
        _checkoutGroupId = null;
        return const [];
      }
      final decoded = jsonDecode(json);
      // Payload v2: {'carts': [...], 'checkoutGroupId': ...?}. Payloads
      // written before the multi-store cart are a single Cart object and
      // read as a one-cart list, so an app update never strands a filled
      // cart.
      final List<dynamic> rawCarts;
      if (decoded is Map<String, dynamic> && decoded['carts'] is List) {
        rawCarts = decoded['carts'] as List;
        _checkoutGroupId = decoded['checkoutGroupId'] as String?;
      } else if (decoded is Map<String, dynamic>) {
        rawCarts = [decoded];
      } else {
        rawCarts = const [];
      }
      _carts = rawCarts
          .map((c) => Cart.fromJson(c as Map<String, dynamic>))
          .where((c) => c.items.isNotEmpty)
          .toList();
      return List.unmodifiable(_carts!);
    } catch (_) {
      _carts = [];
      _checkoutGroupId = null;
      return const [];
    }
  }

  Future<void> _saveCarts() async {
    final prefs = await _getPrefs;
    final carts = _carts ?? const <Cart>[];
    if (carts.isEmpty) {
      // The group dies with the last cart (reviewer #1556).
      _checkoutGroupId = null;
      await prefs.remove(_cartKey);
    } else {
      await prefs.setString(
        _cartKey,
        jsonEncode({
          'version': 2,
          'carts': carts.map((c) => c.toJson()).toList(),
          'checkoutGroupId': _checkoutGroupId,
        }),
      );
    }
  }

  @override
  Future<List<Cart>> addToCart({
    required String merchantId,
    required String merchantName,
    required CartItem item,
    bool keepOtherMerchants = false,
  }) async {
    final normalizedItem = item.id.isEmpty
        ? item.copyWith(id: 'ci_${DateTime.now().microsecondsSinceEpoch}')
        : item;
    final item0 = normalizedItem;
    final carts = await getCarts();
    final targetIndex = carts.indexWhere((c) => c.merchantId == merchantId);
    final target = targetIndex >= 0
        ? _mergeInto(carts[targetIndex], item0)
        : _createNewCart(merchantId, merchantName, item0);
    final next = <Cart>[
      for (final c in carts)
        if (c.merchantId == merchantId) target else if (keepOtherMerchants) c,
      if (targetIndex < 0) target,
    ];
    _carts = next;
    await _saveCarts();
    return List.unmodifiable(next);
  }

  @override
  Future<List<Cart>> updateCartItem({
    required String cartItemId,
    required int quantity,
  }) async {
    if (quantity <= 0) return removeFromCart(cartItemId: cartItemId);
    final carts = await getCarts();
    var found = false;
    final next = carts.map((cart) {
      if (!cart.items.any((i) => i.id == cartItemId)) return cart;
      found = true;
      return _priceCart(
        cart,
        cart.items.map((item) {
          if (item.id == cartItemId) return item.copyWith(quantity: quantity);
          return item;
        }).toList(),
      );
    }).toList();
    if (!found) throw StateError('No active cart');
    _carts = next;
    await _saveCarts();
    return List.unmodifiable(next);
  }

  @override
  Future<List<Cart>> removeFromCart({required String cartItemId}) async {
    final carts = await getCarts();
    final next = <Cart>[];
    var found = false;
    for (final cart in carts) {
      if (!cart.items.any((i) => i.id == cartItemId)) {
        next.add(cart);
        continue;
      }
      found = true;
      final items = cart.items.where((i) => i.id != cartItemId).toList();
      // A store with nothing left in it leaves the cart.
      if (items.isNotEmpty) next.add(_priceCart(cart, items));
    }
    if (!found) throw StateError('No active cart');
    _carts = next;
    await _saveCarts();
    return List.unmodifiable(next);
  }

  @override
  Future<List<Cart>> clearCart({String? merchantId}) async {
    final carts = await getCarts();
    final next = merchantId == null
        ? <Cart>[]
        : carts.where((c) => c.merchantId != merchantId).toList();
    _carts = next;
    await _saveCarts();
    return List.unmodifiable(next);
  }

  @override
  Future<List<Cart>> applyCoupon(
    String merchantId,
    String couponCode, {
    double discount = 0,
  }) async {
    final carts = await getCarts();
    final index = carts.indexWhere((c) => c.merchantId == merchantId);
    if (index < 0) throw StateError('No active cart');
    final cart = carts[index];
    final next = List<Cart>.from(carts);
    // The coupon replaces whatever discount the cart carried. A coupon that
    // arrives with no discount of its own (free delivery on a store that
    // charges none, a fixed coupon worth zero, a percentage of a subtotal
    // that has since emptied) used to leave the previous coupon's discount
    // in place, so the cart kept a discount the code on screen no longer
    // earns and only removeCoupon could clear it.
    next[index] = _priceCart(
      cart.copyWith(couponCode: couponCode, discount: discount),
      cart.items,
    );
    _carts = next;
    await _saveCarts();
    return List.unmodifiable(next);
  }

  @override
  Future<List<Cart>> removeCoupon(String merchantId) async {
    final carts = await getCarts();
    final index = carts.indexWhere((c) => c.merchantId == merchantId);
    if (index < 0) throw StateError('No active cart');
    final cart = carts[index];
    final next = List<Cart>.from(carts);
    next[index] = _priceCart(
      cart.copyWith(couponCode: null, discount: 0),
      cart.items,
    );
    _carts = next;
    await _saveCarts();
    return List.unmodifiable(next);
  }

  /// Merges [item0] into [cart]. Merge key: product + variant + modifiers +
  /// instructions (reviewer #42). Two lines with different variants,
  /// modifier sets or special instructions are different cart lines, not
  /// quantity bumps.
  Cart _mergeInto(Cart cart, CartItem item0) {
    bool sameLine(CartItem a, CartItem b) {
      final am = List<String>.from(a.modifierOptionIds)..sort();
      final bm = List<String>.from(b.modifierOptionIds)..sort();
      return a.productId == b.productId &&
          (a.variantName ?? '') == (b.variantName ?? '') &&
          am.join(',') == bm.join(',') &&
          (a.specialInstructions ?? '') == (b.specialInstructions ?? '');
    }

    final existingIndex = cart.items.indexWhere((i) => sameLine(i, item0));
    if (existingIndex >= 0) {
      final existing = cart.items[existingIndex];
      // Reprice: the incoming line carries the CURRENT price, so the merged
      // line must not keep the old one (order again, price changes).
      final mergedQuantity = existing.quantity + item0.quantity;
      final updated = existing.copyWith(
        quantity: mergedQuantity,
        unitPrice: item0.unitPrice,
        totalPrice: item0.unitPrice * mergedQuantity,
      );
      final items = List<CartItem>.from(cart.items);
      items[existingIndex] = updated;
      return _priceCart(cart, items);
    }
    return _priceCart(cart, [...cart.items, item0]);
  }

  Cart _createNewCart(String merchantId, String merchantName, CartItem item) {
    return _priceCart(
      Cart(
        id: 'cart_${DateTime.now().millisecondsSinceEpoch}',
        merchantId: merchantId,
        merchantName: merchantName,
        items: [item],
        updatedAt: DateTime.now(),
      ),
      [item],
    );
  }

  Cart _priceCart(Cart cart, List<CartItem> items) {
    // The one place a cart's money is computed, and it computes in whole
    // piastres. Before this, four paths (a new cart, a merge, a coupon and a
    // plain rebuild) each wrote their own formula over `double` and nothing
    // rounded, so the app could print a total the till would not honour:
    // a 10% coupon on a 33.35 cart subtracted 3.335 and printed 30.02 where
    // the server rounds the discount to 3.34 and charges 30.01.
    //
    // Reprice every line: the stored totalPrice is what the cart page shows
    // beside the quantity stepper, so it must track unitPrice x quantity
    // through every mutation. The lines used to be passed through stale:
    // 50 EGP x2 showed 50 beside quantity 2 while the subtotal showed 100
    // (CodeRabbit item 1).
    // The unit here is the piastre. The pounds `double` on Cart and CartItem
    // is the wire shape, not the arithmetic: the prefs payload and the
    // checkout payload both carry pounds, so every field written back below
    // is an exact piastre multiple by construction and nothing downstream
    // needs a rounding rule to compare two of them.
    final priced = <CartItem>[];
    var subtotal = 0;
    for (final item in items) {
      final quantity = item.quantity < 0 ? 0 : item.quantity;
      final lineTotal = _piastres(item.unitPrice) * quantity;
      subtotal += lineTotal;
      priced.add(
        item.copyWith(quantity: quantity, totalPrice: _pounds(lineTotal)),
      );
    }
    final fee = _atLeastZero(_piastres(cart.deliveryFee));
    // The till clamps the same shape server-side at
    // LEAST(GREATEST(discount, 0), unit * qty), so a discount the app shows
    // unclamped is a price the server will not honour.
    final discount = _piastres(cart.discount).clamp(0, subtotal + fee);
    return cart.copyWith(
      items: priced,
      subtotal: _pounds(subtotal),
      deliveryFee: _pounds(fee),
      discount: _pounds(discount),
      // Never negative, and by construction: the discount cannot exceed
      // what there is to take it from.
      total: _pounds(subtotal + fee - discount),
      updatedAt: DateTime.now(),
    );
  }
}

/// [pounds] in whole piastres, rounded by the same rule the display uses and
/// the server applies to `numeric(10,2)`.
int _piastres(num pounds) => (roundMoney(pounds) * 100).round();

/// Whole [piastres] back to the pounds the entity and the payload carry.
double _pounds(int piastres) => piastres / 100;

int _atLeastZero(int value) => value < 0 ? 0 : value;
