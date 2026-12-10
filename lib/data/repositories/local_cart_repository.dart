import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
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
  LocalCartRepository({
    required String userId,
    Future<double?> Function(String merchantId)? deliveryFeeReader,
  }) : _cartKey = 'local_cart_$userId',
       _deliveryFeeReader = deliveryFeeReader ?? _readMerchantDeliveryFee;

  final String _cartKey;

  /// Reads the merchant's delivery fee from `merchants_public` — the same
  /// value the checkout reads (and the server charges). Injected so tests
  /// can supply a fee without Supabase; the default reads the row.
  final Future<double?> Function(String merchantId) _deliveryFeeReader;

  /// The merchant's delivery fee from `merchants_public.delivery_fee`.
  /// Null when the merchant sets none, the row is missing, or the read
  /// fails (offline, Supabase not initialised): the caller keeps the
  /// stored fee, so a failed read never wipes a fee that is already
  /// there and never changes what is charged. A failed read is logged
  /// (debugPrint) — never swallowed — so a silent failure cannot leave
  /// the cart showing the wrong total with nothing saying so.
  static Future<double?> _readMerchantDeliveryFee(String merchantId) async {
    if (merchantId.isEmpty) return null;
    try {
      final row = await Supabase.instance.client
          .from('merchants_public')
          .select('delivery_fee')
          .eq('id', merchantId)
          .maybeSingle();
      return (row?['delivery_fee'] as num?)?.toDouble();
    } catch (e) {
      // A failed read is logged, never swallowed: a rejected or failed
      // read leaves the stored fee in place, so without this log the
      // cart would silently show the same wrong total it shows today
      // and nothing — log or screen — would say the read failed. A
      // defect you can see you can fix; a silent one you cannot.
      debugPrint(
        'LocalCartRepository: delivery-fee read failed for merchant '
        '$merchantId: $e',
      );
      return null;
    }
  }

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
    // The cart carries the merchant's real delivery fee from the moment
    // the merchant is determined: the same merchants_public.delivery_fee
    // the checkout reads (and the server charges). The fee is re-read
    // on every add — not only when the stored fee is 0 — because a
    // merchant who changed their fee would otherwise never be caught,
    // and the "matches checkout" claim would hold only until the fee
    // moves. A failed read returns null and keeps the stored fee (and
    // is logged by the reader), so a failed read never wipes a fee
    // that is already there and never changes what is charged.
    final fee = await _deliveryFeeReader(merchantId);
    final priced = fee == null || fee == target.deliveryFee
        ? target
        : target.copyWith(
            deliveryFee: fee,
            total: target.subtotal + fee - target.discount,
            updatedAt: DateTime.now(),
          );
    final next = <Cart>[
      for (final c in carts)
        if (c.merchantId == merchantId) priced else if (keepOtherMerchants) c,
      if (targetIndex < 0) priced,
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
      return _rebuildCart(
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
      if (items.isNotEmpty) next.add(_rebuildCart(cart, items));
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
    final effectiveDiscount = discount > 0 ? discount : cart.discount;
    final next = List<Cart>.from(carts);
    next[index] = cart.copyWith(
      couponCode: couponCode,
      discount: effectiveDiscount,
      total: cart.subtotal + cart.deliveryFee - effectiveDiscount,
      updatedAt: DateTime.now(),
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
    next[index] = cart.copyWith(
      couponCode: null,
      discount: 0,
      total: cart.subtotal + cart.deliveryFee,
      updatedAt: DateTime.now(),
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
      return _rebuildCart(cart, items);
    }
    return _rebuildCart(cart, [...cart.items, item0]);
  }

  Cart _createNewCart(String merchantId, String merchantName, CartItem item) {
    return Cart(
      id: 'cart_${DateTime.now().millisecondsSinceEpoch}',
      merchantId: merchantId,
      merchantName: merchantName,
      items: [item],
      subtotal: item.unitPrice * item.quantity,
      total: item.unitPrice * item.quantity,
      updatedAt: DateTime.now(),
    );
  }

  Cart _rebuildCart(Cart cart, List<CartItem> items) {
    // Reprice every line: the stored totalPrice is what the cart page
    // shows beside the quantity stepper, so it must track
    // unitPrice x quantity through every mutation. The subtotal was
    // already recomputed here, but the lines were passed through stale:
    // 50 EGP x2 showed 50 beside quantity 2 while the subtotal showed
    // 100 (CodeRabbit item 1).
    final priced = items
        .map((i) => i.copyWith(totalPrice: i.unitPrice * i.quantity))
        .toList();
    final subtotal = priced.fold(
      0.0,
      (sum, i) => sum + i.unitPrice * i.quantity,
    );
    return cart.copyWith(
      items: priced,
      subtotal: subtotal,
      total: subtotal + cart.deliveryFee - cart.discount,
      updatedAt: DateTime.now(),
    );
  }
}
