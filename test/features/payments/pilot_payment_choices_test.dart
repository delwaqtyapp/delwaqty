import 'dart:io';

import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

/// What the customer is actually offered at checkout, asserted on the
/// rendered screen — not on the source text. The trial is cash-only: the
/// wallet tile was removed, and a wallet debit can only be refused by the
/// server (INSUFFICIENT_WALLET_BALANCE), which the checkout must answer
/// with a readable top-up message, never a generic error.
///
/// These tests deliberately do NOT grep checkout_page.dart: a source grep
/// passes when a tile is built by a helper in another file, fails on a
/// comment, and goes green when someone renames a variable. A behavior
/// assertion survives the next refactor and still fails if the wallet
/// comes back by mistake.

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

/// Plays a scripted sequence of createOrder outcomes and records the
/// payment method sent with each call.
class _ScriptedOrderRepository implements OrderRepository {
  _ScriptedOrderRepository(this.results);

  /// Each entry is either an Exception to throw or an Order to return.
  final List<Object> results;
  final List<String?> sentPaymentMethods = [];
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
    sentPaymentMethods.add(paymentMethod);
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

Order _placedOrder(String id, String merchantId, String merchantName) => Order(
  id: id,
  merchantId: merchantId,
  merchantName: merchantName,
  subtotal: 100,
  status: OrderStatus.pending,
  createdAt: DateTime(2026, 12, 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // Unreachable on purpose: the fee/ETA providers fail fast and the page
    // falls back to the cart's own delivery fee.
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pumpCheckout(
    WidgetTester tester, {
    String locale = 'en',
    OrderRepository? orderRepo,
    bool walletTopupEnabled = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          if (orderRepo != null)
            orderRepositoryProvider.overrideWithValue(orderRepo),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
          if (walletTopupEnabled)
            walletTopupEnabledProvider.overrideWithValue(true),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => null),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(locale),
          home: const CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final locale in ['en', 'ar']) {
    testWidgets(
      'checkout shows cash only: no wallet payment option is displayed '
      '($locale)',
      (tester) async {
        await pumpCheckout(tester, locale: locale);
        final l10n = AppLocalizations.of(
          tester.element(find.byType(CheckoutPage)),
        );
        // The payment section sits below the fold in the checkout
        // ListView, which builds lazily: scroll it into view first, so
        // the assertion reads what the customer can actually see. The
        // scrollable is named explicitly: the bare default matches every
        // Scrollable on the page (the ListView plus each TextField's own)
        // and throws "too many elements" before any assertion runs.
        await tester.scrollUntilVisible(
          find.text(l10n.cashOnDelivery),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        expect(find.text(l10n.cashOnDelivery), findsOneWidget);
        expect(find.text(l10n.paymentWallet), findsNothing);
      },
    );

    testWidgets(
      'a wallet debit refused by the server is answered with the readable '
      'top-up message, not a generic error ($locale)',
      (tester) async {
        // The wallet tile is gone, so a wallet debit can only reach the
        // server if the balance dropped after the pre-send check — the
        // exact case the checkout maps to the top-up message.
        final orderRepo = _ScriptedOrderRepository([
          Exception('INSUFFICIENT_WALLET_BALANCE: balance too low'),
        ]);
        // The switch is held open here rather than the assertion made
        // looser: this case tests the message and the action the customer
        // is offered, not whether the rollout switch is open today.
        await pumpCheckout(
          tester,
          locale: locale,
          orderRepo: orderRepo,
          walletTopupEnabled: true,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(CheckoutPage)),
        );
        await tester.scrollUntilVisible(
          find.text(l10n.placeOrder),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text(l10n.placeOrder));
        await tester.pumpAndSettle();

        // The checkout refuses: it stays on the page, shows the message
        // the customer can read, and offers the Top Up action.
        expect(orderRepo.calls, 1);
        expect(find.text(l10n.placeOrder), findsOneWidget);
        expect(find.text(l10n.walletPaymentFailed), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(l10n.topUp),
          ),
          findsOneWidget,
        );

        // Flush the snackbar's tracking timer so the tree disposes cleanly.
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }

  testWidgets('placing the order sends the cash rail, not the wallet', (
    tester,
  ) async {
    final orderRepo = _ScriptedOrderRepository([
      _placedOrder('o1', 'm1', 'Store One'),
    ]);
    await pumpCheckout(tester, orderRepo: orderRepo);
    await tester.scrollUntilVisible(
      find.text('Place Order'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();

    expect(orderRepo.calls, 1);
    expect(orderRepo.sentPaymentMethods, ['cash']);

    // Flush the snackbar's tracking timer so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });

  test('wallet top-up does not advertise card or wallet payment', () {
    final source = File(
      'lib/features/customer/wallet/presentation/pages/wallet_topup_page.dart',
    ).readAsStringSync();
    expect(source, isNot(contains("_selectedMethod = 'card'")));
    expect(source, isNot(contains("_selectedMethod = 'wallet'")));
    for (final method in ['cash', 'instapay', 'vodafone_cash']) {
      expect(source, contains("_selectedMethod = '$method'"));
    }
  });
}
