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
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

// Walk defect D5, Riverpod half (2026-12-12, build 854120a8): one uncaught
// Ref._throwIfInvalidUsage during the walk. In _placeOrder the page called
// ref.invalidate after awaits with no mounted guard; if the customer left
// checkout while createOrder was in flight, the invalidate threw, the
// throw landed in the per-store catch, and the cart clear that follows the
// invalidate never ran - the placed store's cart survived for a duplicate
// retry. The fix captures the ProviderContainer before the awaits (it
// outlives the widget) so invalidation and cart clearing complete even
// when the page is gone. This test unmounts checkout mid-order and pins:
// no exception, and the placed cart is still cleared.

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30.0,
    longitude: 31.0,
    detailedAddress: '1 Test St',
  );
}

class _RecordingCart extends CartNotifier {
  var clearCalls = 0;
  final clearedMerchants = <String?>[];

  @override
  Future<List<Cart>> build() async => [
    for (final n in [1, 2])
      Cart(
        id: 'c$n',
        merchantId: 'm$n',
        merchantName: 'Store $n',
        items: [
          CartItem(
            id: 'i$n',
            productId: 'p$n',
            productName: 'Item $n',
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

  @override
  Future<void> clear({String? merchantId}) async {
    clearCalls++;
    clearedMerchants.add(merchantId);
  }

  @override
  Future<String?> getCheckoutGroupId() async => null;

  @override
  Future<void> setCheckoutGroupId(String? groupId) async {}
}

class _BlockingOrderRepository implements OrderRepository {
  final completer = Completer<Order>();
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
  }) {
    calls++;
    // Only the first store blocks; later stores place immediately.
    if (calls == 1) return completer.future;
    return Future.value(_placedOrder());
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

Order _placedOrder() => Order(
  id: 'o1',
  merchantId: 'm1',
  merchantName: 'Store One',
  items: const [],
  subtotal: 100,
  deliveryFee: 10,
  discount: 0,
  total: 110,
  status: OrderStatus.pending,
  createdAt: DateTime(2026, 12, 12),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  testWidgets('leaving checkout mid-order still clears the placed cart', (
    tester,
  ) async {
    final cart = _RecordingCart();
    final orderRepo = _BlockingOrderRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(() => cart),
          multiStoreCartEnabledProvider.overrideWith((ref) async => true),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          // 1383: the Place Order bar confirms the quoted total, so the
          // button only reads Place Order once every store's fee quote
          // has landed. This test's subject is the D5 unmount clearing,
          // so the quote is stubbed settled, as in the other checkout
          // tests; without it the dead test backend fails the quote and
          // the bar shows Retry instead.
          deliveryFeeQuoteProvider.overrideWith((ref, quote) async => 10),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final placeOrder = find.text('Place Order');
    expect(placeOrder, findsOneWidget);
    await tester.ensureVisible(placeOrder);
    await tester.tap(placeOrder);
    await tester.pump();
    expect(orderRepo.calls, 1, reason: 'order request must be in flight');

    // The customer leaves checkout while createOrder is still in flight.
    await tester.pumpWidget(const SizedBox.shrink());
    orderRepo.completer.complete(_placedOrder());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      tester.takeException(),
      isNull,
      reason: 'no invalid-ref throw may escape after unmount',
    );
    expect(
      cart.clearedMerchants,
      contains('m1'),
      reason: 'the placed store cart must be cleared even after unmount',
    );
  });
}
