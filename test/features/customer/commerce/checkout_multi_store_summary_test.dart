import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The cart's merchant lookup, answered. Without it the real repository is
/// asked for m1, throws, and the provider's retry keeps pumpAndSettle from
/// ever settling on the three TOTAL_MISMATCH tests.
class _OpenMerchants implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => Merchant(
    id: id,
    name: 'Test',
    type: MerchantType.restaurant,
    latitude: 0,
    longitude: 0,
    isOpenNow: true,
    createdAt: DateTime(2024),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// pumpAndSettle cannot be used while the total-changed dialog is up: the
/// Place Order button keeps its indeterminate spinner for as long as the order
/// is being placed, and that spinner's ticker never lets the tree settle. A
/// fixed run of frames is enough for the dialog to animate in.
Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _NoLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => null;
}

/// A fixed GPS fix: the page prefills address + delivery pin from it.
class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30.0,
    longitude: 31.0,
    detailedAddress: '1 Test St',
  );
}

Cart oneCart(String merchantId, String merchantName) => Cart(
  id: 'c-$merchantId',
  merchantId: merchantId,
  merchantName: merchantName,
  items: [
    CartItem(
      id: 'i-$merchantId',
      productId: 'p-$merchantId',
      productName: 'Item',
      quantity: 1,
      unitPrice: 100,
      totalPrice: 100,
    ),
  ],
  subtotal: 100,
  deliveryFee: 10,
  total: 110,
  updatedAt: DateTime(2026, 12, 3),
);

/// In-memory CartRepository mirroring LocalCartRepository's group rules:
/// the group dies with the last cart, setCheckoutGroupId writes through.
class _FakeCartRepository implements CartRepository {
  _FakeCartRepository(this.carts, this.groupId);

  List<Cart> carts;
  String? groupId;

  @override
  Future<List<Cart>> getCarts() async => List.unmodifiable(carts);

  @override
  Future<List<Cart>> addToCart({
    required String merchantId,
    required String merchantName,
    required CartItem item,
    bool keepOtherMerchants = false,
  }) async {
    if (!keepOtherMerchants) carts = [];
    final existing = carts.where((c) => c.merchantId == merchantId);
    if (existing.isNotEmpty) {
      final cart = existing.first;
      carts = [
        for (final c in carts)
          c.merchantId == merchantId
              ? Cart(
                  id: c.id,
                  merchantId: c.merchantId,
                  merchantName: c.merchantName,
                  items: [...c.items, item],
                  subtotal: c.subtotal + item.unitPrice * item.quantity,
                  deliveryFee: c.deliveryFee,
                  total: c.total + item.unitPrice * item.quantity,
                  updatedAt: c.updatedAt,
                )
              : c,
      ];
    } else {
      carts = [
        ...carts,
        Cart(
          id: 'c-$merchantId',
          merchantId: merchantId,
          merchantName: merchantName,
          items: [item],
          subtotal: item.unitPrice * item.quantity,
          deliveryFee: 10,
          total: item.unitPrice * item.quantity + 10,
          updatedAt: DateTime(2026, 12, 3),
        ),
      ];
    }
    return List.unmodifiable(carts);
  }

  @override
  Future<List<Cart>> updateCartItem({
    required String cartItemId,
    required int quantity,
  }) async => List.unmodifiable(carts);

  @override
  Future<List<Cart>> removeFromCart({required String cartItemId}) async =>
      List.unmodifiable(carts);

  @override
  Future<List<Cart>> clearCart({String? merchantId}) async {
    carts = merchantId == null
        ? []
        : carts.where((c) => c.merchantId != merchantId).toList();
    if (carts.isEmpty) groupId = null;
    return List.unmodifiable(carts);
  }

  @override
  Future<List<Cart>> applyCoupon(
    String merchantId,
    String couponCode, {
    double discount = 0,
  }) async => List.unmodifiable(carts);

  @override
  Future<List<Cart>> removeCoupon(String merchantId) async =>
      List.unmodifiable(carts);

  @override
  Future<String?> getCheckoutGroupId() async => groupId;

  @override
  Future<void> setCheckoutGroupId(String? groupId) async {
    this.groupId = groupId;
  }
}

/// Plays a scripted sequence of createOrder outcomes and records the
/// checkout group id sent with each call.
class _ScriptedOrderRepository implements OrderRepository {
  _ScriptedOrderRepository(this.results);

  /// Each entry is either an Exception to throw or an Order to return.
  final List<Object> results;
  final List<String?> sentGroupIds = [];

  /// The payment method each call carried. A behaviour test asserts on this,
  /// not on the text of checkout_page.dart: a rail reached through a helper
  /// in another file never shows up here as anything but what was sent.
  final List<String?> sentPaymentMethods = [];

  /// The total each call carried as the number the customer was shown. The
  /// point of 1268 is that this equals the number on the button, so a test
  /// asserts on it rather than on the text of checkout_page.dart.
  final List<double?> sentExpectedTotals = [];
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
    double? expectedTotal,
  }) async {
    sentGroupIds.add(checkoutGroupId);
    sentPaymentMethods.add(paymentMethod);
    sentExpectedTotals.add(expectedTotal);
    final result = results[calls++];
    if (result is Exception) throw result;
    return result as Order;
  }

  @override
  Future<List<Order>> getOrders({
    OrderStatus? status,
    int limit = 20,
    int offset = 0,
  }) async => const [];

  @override
  Future<Order?> getOrderById(String id) async => null;

  @override
  Future<Order> cancelOrder({required String orderId, String? reason}) =>
      throw UnimplementedError();
}

Order placedOrder(String id, String merchantId, String merchantName) => Order(
  id: id,
  merchantId: merchantId,
  merchantName: merchantName,
  subtotal: 100,
  status: OrderStatus.pending,
  createdAt: DateTime(2026, 12, 3),
);

/// One cart, one store, 10 EGP delivery fee, 100 EGP subtotal.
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
      deliveryFee: 10,
      total: 110,
      updatedAt: DateTime(2026, 12, 3),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // Unreachable on purpose: the fee/ETA providers fail fast and the page
    // falls back to the cart's own delivery fee.
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pumpCheckout(WidgetTester tester, {String? groupId}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_NoLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => groupId),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('one cart + persisted group: the summary shows the +5 and '
      // Ruling 17:21 (his voice note) and 17:25 (per amount over uniform
      // decimals): a whole amount prints with no decimal point, an amount with
      // any fraction prints exactly two. This expectation encoded the padding
      // that ruling repeals, so it now asserts the whole form.
      'the total includes it (reviewer #1560)', (tester) async {
    await pumpCheckout(tester, groupId: 'group-1');

    // Fee 10 + 5 surcharge; subtotal 100; total 115.
    expect(find.text('15 EGP'), findsWidgets);
    expect(find.text('115 EGP'), findsWidgets);
    expect(find.text('110 EGP'), findsNothing);
  });

  testWidgets('one cart, no group: no surcharge', (tester) async {
    await pumpCheckout(tester);

    expect(find.text('10 EGP'), findsWidgets);
    expect(find.text('110 EGP'), findsWidgets);
    expect(find.text('15 EGP'), findsNothing);
  });

  testWidgets('one cart: the total sent is the total the button showed, '
      'platform credit included (1268)', (tester) async {
    final orderRepo = _ScriptedOrderRepository([
      placedOrder('o1', 'm1', 'Store One'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
          // The customer is shown 100 + 10 - 15 = 95. The cart's own total is
          // 110: it knows nothing about the platform credit, so sending it
          // would charge a number the customer never saw and the server would
          // refuse the order with TOTAL_MISMATCH.
          platformCreditProvider.overrideWith((ref, due) async => 15.0),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The button's number, and the number the server must be told, are one.
    expect(find.text('95 EGP'), findsWidgets);

    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();

    expect(orderRepo.calls, 1);
    expect(orderRepo.sentExpectedTotals.single, 95.0);

    // Flush the cart-change debounce timer so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('TOTAL_MISMATCH: the server total is shown and only an explicit '
      'yes sends it (1268)', (tester) async {
    final orderRepo = _ScriptedOrderRepository([
      Exception(
        'TOTAL_MISMATCH: this order totals 120.00 but the customer was shown 95.00',
      ),
      placedOrder('o1', 'm1', 'Store One'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          merchantRepositoryProvider.overrideWithValue(_OpenMerchants()),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
          platformCreditProvider.overrideWith((ref, due) async => 15.0),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Place Order'));
    await _pumpFrames(tester);

    // The screen said 95 and the server said 120. Nothing is re-sent yet: the
    // customer is shown the server's number and asked about it.
    expect(orderRepo.calls, 1);
    expect(find.text('The total has changed'), findsOneWidget);
    // The figure is the server's, with its piastres, and the exact string the
    // l10n template produces - not merely "something containing 120".
    expect(
      find.text('This order now totals 120 EGP. Place it at this price?'),
      findsOneWidget,
    );

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    // The retry carries the number the customer just agreed to, not the one
    // the stale screen computed.
    expect(orderRepo.calls, 2);
    expect(orderRepo.sentExpectedTotals[1], 120.0);

    // Flush the cart-change debounce timer so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('TOTAL_MISMATCH: a change inside the same pound is still '
      'visible, because the dialog states the piastres (1268)', (tester) async {
    final orderRepo = _ScriptedOrderRepository([
      Exception(
        'TOTAL_MISMATCH: this order totals 95.40 but the customer was shown 95.00',
      ),
      placedOrder('o1', 'm1', 'Store One'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          merchantRepositoryProvider.overrideWithValue(_OpenMerchants()),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
          platformCreditProvider.overrideWith((ref, due) async => 15.0),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Place Order'));
    await _pumpFrames(tester);

    // The screen behind the dialog reads 95 EGP and the server's 95.40 rounds
    // to the same pound. A dialog that dropped the piastres would say 95 too,
    // and the customer would be asked to accept a price that reads as the one
    // already on screen - the guard firing with nothing to see.
    expect(find.text('95 EGP'), findsWidgets);
    expect(
      find.text('This order now totals 95.40 EGP. Place it at this price?'),
      findsOneWidget,
    );
    expect(
      find.text('This order now totals 95 EGP. Place it at this price?'),
      findsNothing,
    );

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(orderRepo.calls, 2);
    expect(orderRepo.sentExpectedTotals[1], 95.4);

    // Flush the cart-change debounce timer so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('TOTAL_MISMATCH declined: the order is not placed (1268)', (
    tester,
  ) async {
    final orderRepo = _ScriptedOrderRepository([
      Exception(
        'TOTAL_MISMATCH: this order totals 120.00 but the customer was shown 95.00',
      ),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          merchantRepositoryProvider.overrideWithValue(_OpenMerchants()),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
          platformCreditProvider.overrideWith((ref, due) async => 15.0),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Place Order'));
    await _pumpFrames(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(orderRepo.calls, 1);
    expect(orderRepo.sentExpectedTotals, [95.0]);

    // Flush the cart-change debounce timer so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('group persisted, carts cleared, one store added: the +5 '
      'disappears (reviewer #1564)', (tester) async {
    final cartRepo = _FakeCartRepository([
      oneCart('m1', 'Store One'),
      oneCart('m2', 'Store Two'),
    ], 'group-1');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_NoLocation.new),
          cartRepositoryProvider.overrideWithValue(cartRepo),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Persisted group: every remaining store pays the +5, so the two
    // 10 EGP fees show as 30 and the total includes both surcharges.
    expect(find.text('30 EGP'), findsWidgets);
    expect(find.text('230 EGP'), findsWidgets);

    // Clearing the carts elsewhere drops the persisted group; adding one
    // store back must not resurrect the surcharge (the provider watches
    // the carts now).
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CheckoutPage)),
    );
    await container.read(cartProvider.notifier).clear();
    await container
        .read(cartProvider.notifier)
        .addToCart(
          merchantId: 'm1',
          merchantName: 'Store One',
          item: const CartItem(
            id: 'i1',
            productId: 'p1',
            productName: 'Item',
            quantity: 1,
            unitPrice: 100,
            totalPrice: 100,
          ),
        );
    await tester.pumpAndSettle();

    expect(await cartRepo.getCheckoutGroupId(), isNull);
    expect(find.text('30 EGP'), findsNothing);
    expect(find.text('230 EGP'), findsNothing);
    expect(find.text('10 EGP'), findsWidgets);
    expect(find.text('110 EGP'), findsWidgets);

    // Flush the cart-change debounce timer so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('CHECKOUT_GROUP_EXPIRED: the fresh group id replaces the '
      'stale persisted one (reviewer #1565)', (tester) async {
    final cartRepo = _FakeCartRepository([
      oneCart('m1', 'Store One'),
      oneCart('m2', 'Store Two'),
    ], 'old-group');
    final orderRepo = _ScriptedOrderRepository([
      Exception('CHECKOUT_GROUP_EXPIRED: group older than 30 minutes'),
      placedOrder('o1', 'm1', 'Store One'),
      Exception('network down'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartRepositoryProvider.overrideWithValue(cartRepo),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();

    // First attempt sent the stale id; the retry sent one fresh id for
    // both stores, and that fresh id is what stays persisted.
    expect(orderRepo.calls, 3);
    expect(orderRepo.sentGroupIds[0], 'old-group');
    final freshId = orderRepo.sentGroupIds[1];
    expect(freshId, isNotNull);
    expect(freshId, isNot('old-group'));
    expect(orderRepo.sentGroupIds[2], freshId);
    expect(await cartRepo.getCheckoutGroupId(), freshId);

    // Flush the snackbar's tracking timer so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('checkout offers cash only, and cash is what it sends', (
    tester,
  ) async {
    // The call is made to fail after it is recorded: on success the page
    // navigates with context.go, and this harness has no router. What the
    // test is about - which method leaves the app - happens before that.
    final orderRepo = _ScriptedOrderRepository([
      Exception('recorded, then stopped'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(tester.element(find.byType(CheckoutPage)));

    // On the rendered screen: the cash rail is offered, no wallet option is.
    expect(find.text(l10n.cashOnDelivery), findsOneWidget);
    expect(find.text(l10n.paymentWallet), findsNothing);

    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();

    // What left the app. This is the assertion that survives a refactor:
    // whatever builds the request, a wallet method reaches here or it does
    // not, and the test does not care which file the decision lives in.
    expect(orderRepo.sentPaymentMethods, ['cash']);

    // Flush the snackbar and cart timers so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });
}
