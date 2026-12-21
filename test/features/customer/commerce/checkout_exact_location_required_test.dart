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

// Walk defect D2 (2026-12-12, build 854120a8): with a free-text address and
// no exact location, tapping Place Order produced no visible outcome - no
// navigation, no validation message, no network failure. These tests pin
// the refusal so it can never be silent again: a persistent inline error
// under the address field plus a snackbar whose action opens the map
// picker, and no order sent. The positive control places the order when
// an exact location exists.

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

class _CountingOrderRepository implements OrderRepository {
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
    // Stop after recording: on success the page navigates with context.go
    // and this harness has no router.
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // Unreachable on purpose: the fee/ETA providers fail fast and the page
    // falls back to the cart's own delivery fee.
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<_CountingOrderRepository> pumpCheckout(
    WidgetTester tester, {
    required bool withLocation,
    Locale locale = const Locale('en'),
  }) async {
    final orderRepo = _CountingOrderRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(
            withLocation ? _FixedLocation.new : _NoLocation.new,
          ),
          cartProvider.overrideWith(_OneCart.new),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          // 1383: the fee quote is orthogonal to location gating;
          // stand in a settled quote so placement reaches the
          // location checks this file pins.
          deliveryFeeQuoteProvider.overrideWith((ref, quote) async => 10),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: const CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return orderRepo;
  }

  testWidgets('place order without an exact location refuses visibly: '
      'persistent inline error + map-picker action, no order sent', (
    tester,
  ) async {
    final orderRepo = await pumpCheckout(tester, withLocation: false);
    final l10n = AppLocalizations.of(tester.element(find.byType(CheckoutPage)));

    // Free-text address only - the exact walk v4 shape.
    await tester.enterText(find.byType(TextField).first, 'Nahia, Giza');
    await tester.pump();

    await tester.tap(find.text(l10n.placeOrder));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The refusal is on screen and names the fix; the snackbar carries an
    // action that opens the map picker.
    expect(find.text(l10n.exactLocationRequired), findsWidgets);
    expect(find.text(l10n.pickOnMap), findsOneWidget);
    expect(orderRepo.calls, 0);

    // The inline error outlives the snackbar: after the snackbar's
    // lifetime the screen still says what is missing. Silence after a
    // few seconds was the walk defect.
    // Dismiss the snackbar: the inline error must remain without it.
    // (The snackbar's own lifetime is framework behaviour; what this
    // test pins is that the refusal does not depend on it.)
    ScaffoldMessenger.of(tester.element(find.byType(CheckoutPage)))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(find.text(l10n.pickOnMap), findsNothing);
    expect(find.text(l10n.exactLocationRequired), findsOneWidget);
    expect(orderRepo.calls, 0);

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the refusal speaks Arabic in the Arabic locale', (tester) async {
    final orderRepo = await pumpCheckout(
      tester,
      withLocation: false,
      locale: const Locale('ar'),
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(CheckoutPage)));

    await tester.enterText(find.byType(TextField).first, 'ناهيا الجيزة');
    await tester.pump();

    await tester.tap(find.text(l10n.placeOrder));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(l10n.exactLocationRequired), findsWidgets);
    expect(find.text(l10n.pickOnMap), findsOneWidget);
    expect(orderRepo.calls, 0);

    // Dismiss the snackbar: the inline error must remain without it.
    // (The snackbar's own lifetime is framework behaviour; what this
    // test pins is that the refusal does not depend on it.)
    ScaffoldMessenger.of(tester.element(find.byType(CheckoutPage)))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(find.text(l10n.pickOnMap), findsNothing);
    expect(find.text(l10n.exactLocationRequired), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a saved-address chip clears the address-required error '
      'it answers (review HOLD 7657716565/7657703398)', (tester) async {
    final orderRepo = _CountingOrderRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_NoLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          // 1383: the fee quote is orthogonal to location gating;
          // stand in a settled quote so placement reaches the
          // location checks this file pins.
          deliveryFeeQuoteProvider.overrideWith((ref, quote) async => 10),
          checkoutSavedAddressesProvider.overrideWith(
            (_) async => [
              {
                'id': 'a1',
                'label': 'Home',
                'address': '12 Nile St',
                'latitude': 30.0,
                'longitude': 31.0,
                'is_default': true,
              },
            ],
          ),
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

    // Clear the prefilled address, then refuse: the error shows.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();
    await tester.tap(find.text(l10n.placeOrder));
    await tester.pump();
    expect(find.text(l10n.addressRequired), findsWidgets);
    expect(orderRepo.calls, 0);

    // Picking the saved address fills the field and the pin without
    // firing onChanged; the error must clear and the order must send.
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(tester.element(find.byType(CheckoutPage)))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(find.text(l10n.addressRequired), findsNothing);
    expect(find.text(l10n.exactLocationRequired), findsNothing);

    await tester.tap(find.text(l10n.placeOrder));
    await tester.pumpAndSettle();
    expect(orderRepo.calls, 1);

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a late prefill clears the address-required error in the '
      'frame that fills the field', (tester) async {
    final orderRepo = _CountingOrderRepository();
    final addresses = Completer<List<Map<String, dynamic>>>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_NoLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          orderRepositoryProvider.overrideWithValue(orderRepo),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          // 1383: the fee quote is orthogonal to location gating;
          // stand in a settled quote so placement reaches the
          // location checks this file pins.
          deliveryFeeQuoteProvider.overrideWith((ref, quote) async => 10),
          checkoutSavedAddressesProvider.overrideWith((_) => addresses.future),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: CheckoutPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final l10n = AppLocalizations.of(tester.element(find.byType(CheckoutPage)));

    // Refuse first: empty field, addresses still loading.
    await tester.tap(find.text(l10n.placeOrder));
    await tester.pump();
    expect(find.text(l10n.addressRequired), findsWidgets);

    // The saved addresses land; prefill fills the field inside build.
    addresses.complete([
      {
        'id': 'a1',
        'label': 'Home',
        'address': '12 Nile St',
        'latitude': 30.0,
        'longitude': 31.0,
        'is_default': true,
      },
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    ScaffoldMessenger.of(tester.element(find.byType(CheckoutPage)))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();

    expect(find.text(l10n.addressRequired), findsNothing);
    expect(find.text(l10n.exactLocationRequired), findsNothing);

    await tester.tap(find.text(l10n.placeOrder));
    await tester.pumpAndSettle();
    expect(orderRepo.calls, 1);

    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('positive control: with an exact location the order is sent '
      'and no location error shows', (tester) async {
    final orderRepo = await pumpCheckout(tester, withLocation: true);
    final l10n = AppLocalizations.of(tester.element(find.byType(CheckoutPage)));

    await tester.tap(find.text(l10n.placeOrder));
    await tester.pumpAndSettle();

    expect(orderRepo.calls, 1);
    expect(find.text(l10n.exactLocationRequired), findsNothing);

    await tester.pump(const Duration(seconds: 1));
  });
}
