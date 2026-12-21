import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/coupon.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/coupon_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The checkout must confirm the total create_order charges. The server
/// quotes through quote_delivery_fee(merchant, destination) and never
/// charges above the stored quote (1383); these tests stand in a fake
/// resolver for that RPC and prove the displayed fee, the confirmed
/// total and the coupon cap all come from the quote for the
/// destination picked on screen — never from the shop's base price
/// the cart cached (15 EGP in every cart below).

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

/// The destination picked on screen: the page prefills address + pin.
class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30.0,
    longitude: 31.0,
    detailedAddress: '1 Test St',
  );
}

/// One cart whose cached fee is the shop's 15 EGP base price.
class _OneCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => [
    Cart(
      id: 'c1',
      merchantId: 'm1',
      merchantName: 'Store One',
      items: const [
        CartItem(
          id: 'i1',
          productId: 'p1',
          productName: 'Item',
          quantity: 1,
          unitPrice: 100,
          totalPrice: 100,
        ),
      ],
      subtotal: 100,
      deliveryFee: 15,
      total: 115,
      updatedAt: DateTime(2026, 12, 12),
    ),
  ];
}

/// Records every quote request and answers through [handler], the way
/// quote_delivery_fee answers checkout.
class _FakeResolver {
  _FakeResolver(this.handler);

  Future<double> Function(DeliveryFeeQuoteRequest quote) handler;
  final requests = <DeliveryFeeQuoteRequest>[];

  Future<double> call(DeliveryFeeQuoteRequest quote) {
    requests.add(quote);
    return handler(quote);
  }
}

/// Records the placement attempt, then stops it: on success the page
/// navigates with context.go and this harness has no router.
class _RecordingOrderRepository implements OrderRepository {
  var calls = 0;

  @override
  Future<Order> createOrder({
    required String merchantId,
    required String merchantName,
    required List<CartItem> items,
    required double subtotal,
    required double deliveryFee,
    required double discount,
    required double total,
    String? deliveryAddress,
    double? deliveryLatitude,
    double? deliveryLongitude,
    String? paymentMethod,
    String? specialInstructions,
    String? couponCode,
    String? idempotencyKey,
    String? checkoutGroupId,
    String? recipientName,
    String? recipientPhone,
  }) async {
    calls++;
    throw Exception('recorded, then stopped');
  }

  @override
  Future<List<Order>> getOrders({
    Set<OrderStatus>? statuses,
    int limit = 20,
    int offset = 0,
  }) async => const [];

  @override
  Future<Order?> getOrderById(String id) async => null;

  @override
  Future<Order> cancelOrder({required String orderId, String? reason}) =>
      throw UnimplementedError();
}

class _FakeCouponRepository implements CouponRepository {
  @override
  Future<Coupon?> validateCoupon(String code, double orderTotal) async =>
      Coupon(
        id: 'coupon-$code',
        code: code,
        type: code == 'FREE' ? CouponType.freeDelivery : CouponType.fixed,
        value: code == 'FREE' ? 0 : 200,
      );

  @override
  Future<List<Coupon>> getAvailableCoupons() async => const [];

  @override
  Future<Coupon?> getCouponByCode(String code) async => null;

  @override
  Future<Coupon> applyCoupon(String code, double orderTotal) =>
      throw UnimplementedError();

  @override
  Future<List<Coupon>> getMerchantCoupons(String merchantId) async => const [];

  @override
  Future<CouponStatus> getCouponStatus(String code) async =>
      CouponStatus.active;
}

/// In-memory cart store that records the discount each coupon apply
/// computed, so the cap's fee source is directly observable.
class _RecordingCartRepository implements CartRepository {
  _RecordingCartRepository(this.carts);

  List<Cart> carts;
  final appliedDiscounts = <double>[];

  @override
  Future<List<Cart>> getCarts() async => List.unmodifiable(carts);

  @override
  Future<List<Cart>> applyCoupon(
    String merchantId,
    String couponCode, {
    double discount = 0,
  }) async {
    appliedDiscounts.add(discount);
    carts = [
      for (final c in carts)
        c.merchantId == merchantId
            ? Cart(
                id: c.id,
                merchantId: c.merchantId,
                merchantName: c.merchantName,
                items: c.items,
                subtotal: c.subtotal,
                deliveryFee: c.deliveryFee,
                discount: discount,
                total: c.subtotal + c.deliveryFee - discount,
                couponCode: couponCode,
                updatedAt: c.updatedAt,
              )
            : c,
    ];
    return List.unmodifiable(carts);
  }

  @override
  Future<List<Cart>> addToCart({
    required String merchantId,
    required String merchantName,
    required CartItem item,
    bool keepOtherMerchants = false,
  }) async => List.unmodifiable(carts);

  @override
  Future<List<Cart>> updateCartItem({
    required String cartItemId,
    required int quantity,
  }) async => List.unmodifiable(carts);

  @override
  Future<List<Cart>> removeFromCart({required String cartItemId}) async =>
      List.unmodifiable(carts);

  @override
  Future<List<Cart>> clearCart({String? merchantId}) async =>
      List.unmodifiable(carts);

  @override
  Future<List<Cart>> removeCoupon(String merchantId) async =>
      List.unmodifiable(carts);

  @override
  Future<String?> getCheckoutGroupId() async => null;

  @override
  Future<void> setCheckoutGroupId(String? groupId) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // Unreachable on purpose: every provider except the overridden fee
    // quote fails fast.
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pumpCheckout(
    WidgetTester tester, {
    required _FakeResolver resolver,
    _RecordingOrderRepository? orderRepo,
    _RecordingCartRepository? cartRepo,
    bool settle = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          if (cartRepo != null)
            cartRepositoryProvider.overrideWithValue(cartRepo)
          else
            cartProvider.overrideWith(_OneCart.new),
          if (orderRepo != null)
            orderRepositoryProvider.overrideWithValue(orderRepo),
          couponRepositoryProvider.overrideWithValue(_FakeCouponRepository()),
          deliveryFeeQuoteProvider.overrideWith(
            (ref, quote) => resolver(quote),
          ),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => null),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('region rule: the destination fee is displayed and '
      'confirmed, not the shop base price', (tester) async {
    // The resolver prices this destination at 24 (a region rule); the
    // shop's base price, and the cart's cached fee, is 15.
    final resolver = _FakeResolver(
      (quote) async =>
          quote.latitude == 30.0 && quote.longitude == 31.0 ? 24 : 15,
    );
    final orderRepo = _RecordingOrderRepository();
    await pumpCheckout(tester, resolver: resolver, orderRepo: orderRepo);

    // The quote was requested for this merchant and this destination.
    expect(resolver.requests, isNotEmpty);
    expect(
      resolver.requests.every(
        (q) =>
            q.merchantId == 'm1' && q.latitude == 30.0 && q.longitude == 31.0,
      ),
      isTrue,
    );

    // Displayed == charged: fee 24, total 100 + 24. The base-price
    // total (115) appears nowhere.
    expect(find.text('24 EGP'), findsWidgets);
    expect(find.text('124 EGP'), findsWidgets);
    expect(find.text('115 EGP'), findsNothing);
    expect(find.text('15 EGP'), findsNothing);

    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();
    expect(orderRepo.calls, 1);

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('automatic pricing: the resolver final fee is displayed', (
    tester,
  ) async {
    // google_auto: the resolver returns the distance-priced fee itself.
    final resolver = _FakeResolver((quote) async => 37.5);
    await pumpCheckout(tester, resolver: resolver);

    expect(find.text('37.50 EGP'), findsWidgets);
    expect(find.text('137.50 EGP'), findsWidgets);
    expect(find.text('115 EGP'), findsNothing);
  });

  testWidgets('while the quote loads, nothing can be confirmed', (
    tester,
  ) async {
    final completer = Completer<double>();
    final resolver = _FakeResolver((quote) => completer.future);
    final orderRepo = _RecordingOrderRepository();
    await pumpCheckout(
      tester,
      resolver: resolver,
      orderRepo: orderRepo,
      settle: false,
    );

    expect(find.text('Calculating delivery fee…'), findsWidgets);
    expect(find.text('Place Order'), findsNothing);
    expect(find.text('115 EGP'), findsNothing);

    // Tapping the pending button places nothing.
    await tester.tap(find.text('Calculating delivery fee…').last);
    await tester.pump(const Duration(milliseconds: 100));
    expect(orderRepo.calls, 0);

    completer.complete(24);
    await tester.pumpAndSettle();
    expect(find.text('124 EGP'), findsWidgets);

    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();
    expect(orderRepo.calls, 1);

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a failed quote blocks confirmation until retry succeeds', (
    tester,
  ) async {
    var fail = true;
    final resolver = _FakeResolver((quote) async {
      if (fail) throw StateError('PRICING_UNAVAILABLE');
      return 24;
    });
    final orderRepo = _RecordingOrderRepository();
    await pumpCheckout(tester, resolver: resolver, orderRepo: orderRepo);

    expect(find.text('Couldn\'t calculate the delivery fee'), findsWidgets);
    expect(find.text('Place Order'), findsNothing);
    expect(find.text('124 EGP'), findsNothing);
    expect(orderRepo.calls, 0);

    fail = false;
    await tester.tap(find.text('Retry').first);
    await tester.pumpAndSettle();

    expect(find.text('124 EGP'), findsWidgets);
    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();
    expect(orderRepo.calls, 1);

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the coupon cap is priced from the quoted fee', (tester) async {
    final resolver = _FakeResolver((quote) async => 24);
    final cartRepo = _RecordingCartRepository([
      Cart(
        id: 'c1',
        merchantId: 'm1',
        merchantName: 'Store One',
        items: const [
          CartItem(
            id: 'i1',
            productId: 'p1',
            productName: 'Item',
            quantity: 1,
            unitPrice: 100,
            totalPrice: 100,
          ),
        ],
        subtotal: 100,
        deliveryFee: 15,
        total: 115,
        updatedAt: DateTime(2026, 12, 12),
      ),
    ]);
    await pumpCheckout(tester, resolver: resolver, cartRepo: cartRepo);

    final l10n = AppLocalizations.of(tester.element(find.byType(CheckoutPage)));
    // The coupon field sits below the fold; the lazy list builds it only
    // once scrolled to. The hint finder stops matching once a code is
    // typed, so the second entry addresses the field by position
    // (address, note, coupon).
    final couponField = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == l10n.enterCouponCode,
    );
    await tester.scrollUntilVisible(
      couponField,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // Free delivery discounts the quoted fee (24), not the base (15).
    await tester.enterText(couponField, 'FREE');
    await tester.ensureVisible(find.text(l10n.apply));
    await tester.tap(find.text(l10n.apply));
    await tester.pumpAndSettle();
    expect(cartRepo.appliedDiscounts, [24]);
    expect(find.text('-24 EGP'), findsWidgets);

    // A 200 fixed coupon caps at subtotal + quoted fee (124), not at
    // subtotal + base price (115). The field is addressed by its hint
    // again: after the scroll the lazy list may have dropped the
    // address and note fields, so a positional index is not stable.
    await tester.enterText(couponField, 'BIG');
    await tester.ensureVisible(find.text(l10n.apply));
    await tester.tap(find.text(l10n.apply));
    await tester.pumpAndSettle();
    expect(cartRepo.appliedDiscounts, [24, 124]);

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an expired quote cannot place an order at the stale fee: '
      'the tap re-quotes and a moved fee needs a fresh confirmation', (
    tester,
  ) async {
    // The customer dwells past the server quote's 10-minute life: the
    // fee confirmed on screen is 30, but by tap time the server
    // resolves 40 (1383 test N4 charges the fresh fee once a quote
    // lapses). The tap must re-quote, place nothing against the
    // stale 130 total, and show 140 for a fresh confirmation.
    var serverFee = 30.0;
    final resolver = _FakeResolver((quote) async => serverFee);
    final orderRepo = _RecordingOrderRepository();
    await pumpCheckout(tester, resolver: resolver, orderRepo: orderRepo);
    expect(find.text('130 EGP'), findsWidgets);

    serverFee = 40;
    await tester.tap(find.text('Place Order'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(orderRepo.calls, 0);
    expect(find.text('140 EGP'), findsWidgets);
    expect(find.text('130 EGP'), findsNothing);
    expect(
      find.text(
        'The delivery fee changed. Please review the new total, then place your order.',
      ),
      findsWidgets,
    );

    // Let the notice expire, then confirm the new total.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();
    expect(orderRepo.calls, 1);

    await tester.pump(const Duration(seconds: 1));
  });

  test('the quote key carries the destination: a new pin re-quotes', () async {
    final resolver = _FakeResolver((quote) async => quote.latitude);
    final container = ProviderContainer(
      overrides: [
        deliveryFeeQuoteProvider.overrideWith((ref, quote) => resolver(quote)),
      ],
    );
    addTearDown(container.dispose);

    const home = (merchantId: 'm1', latitude: 30.0, longitude: 31.0);
    const away = (merchantId: 'm1', latitude: 29.0, longitude: 31.0);
    expect(await container.read(deliveryFeeQuoteProvider(home).future), 30);
    expect(await container.read(deliveryFeeQuoteProvider(away).future), 29);
    // Same destination again: the cached quote answers, no new request.
    expect(await container.read(deliveryFeeQuoteProvider(home).future), 30);
    expect(resolver.requests, [home, away]);
  });

  test('a pending quote re-quotes until the distance settles', () async {
    // Cold route: the server first prices on the straight line with
    // is_final false while the road fetch is in flight, then the
    // recovered road fee lands. The confirmed fee is the settled
    // one, and the re-quote stops as soon as it is final.
    final answers = <({double fee, bool isFinal})>[
      (fee: 26.0, isFinal: false),
      (fee: 26.0, isFinal: false),
      (fee: 30.0, isFinal: true),
    ];
    var calls = 0;
    final fee = await settleDeliveryFeeQuote(
      () async => answers[calls++],
      retryDelay: Duration.zero,
    );
    expect(fee, 30);
    expect(calls, 3);
  });

  test('a quote that never settles stands at the straight-line fee', () async {
    // Bounded: after maxAttempts the last quote is confirmed as-is;
    // the server honors it at charge, so the customer is never
    // charged above it.
    var calls = 0;
    final fee = await settleDeliveryFeeQuote(
      () async {
        calls++;
        return (fee: 26.0, isFinal: false);
      },
      maxAttempts: 4,
      retryDelay: Duration.zero,
    );
    expect(fee, 26);
    expect(calls, 4);
  });
}
