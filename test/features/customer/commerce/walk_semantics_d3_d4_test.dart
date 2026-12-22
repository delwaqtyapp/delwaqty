import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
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
import 'package:delwaqty/features/customer/commerce/presentation/pages/cart_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

// Walk defects D3/D4 (2026-12-12, build 854120a8): on the cart page the
// item row exposed only the Decrease/Increase controls to the semantics
// tree - the product name and price a sighted user reads were not
// announced. On checkout, the Cash on Delivery tile was visually selected
// but carried no checked state (no aria-checked on web), so a screen
// reader could not tell which payment method was chosen. These tests pin
// both: the cart line announces name + price + quantity + line total, and
// the payment tile exposes a real checked state in a mutually exclusive
// group.

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _NoLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => null;
}

class _OneCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => [
    Cart(
      id: 'c1',
      merchantId: 'm1',
      merchantName: 'Pilot Restaurant - Mo3tamadia',
      items: const [
        CartItem(
          id: 'i1',
          productId: 'p1',
          productName: 'Mixed grill',
          quantity: 2,
          unitPrice: 150,
          totalPrice: 300,
        ),
      ],
      subtotal: 300,
      deliveryFee: 15,
      total: 315,
      updatedAt: DateTime(2026, 12, 3),
    ),
  ];
}

class _StubOrderRepository implements OrderRepository {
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
  }) => throw UnimplementedError();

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
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  overrides() => [
    authStateProvider.overrideWith(_FakeAuth.new),
    userLocationProvider.overrideWith(_NoLocation.new),
    cartProvider.overrideWith(_OneCart.new),
    orderRepositoryProvider.overrideWithValue(_StubOrderRepository()),
  ];

  Widget app(Widget home) => ProviderScope(
    overrides: overrides(),
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );

  List<String> allSemanticsLabels(WidgetTester tester) {
    final labels = <String>[];
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.label.isNotEmpty) labels.add(data.label);
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!);
    return labels;
  }

  testWidgets('D3: cart line announces name, price, quantity and total', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app(const CartPage()));
    await tester.pumpAndSettle();

    final labels = allSemanticsLabels(tester);
    final line = labels.where((l) => l.contains('Mixed grill')).toList();
    expect(
      line,
      isNotEmpty,
      reason: 'no semantics node names the cart item; labels were: $labels',
    );
    final joined = line.join(' | ');
    expect(joined, contains('150'), reason: 'unit price not announced');
    expect(joined, contains('300'), reason: 'line total not announced');
    expect(joined, contains('2'), reason: 'quantity not announced');

    // The quantity controls stay separate actionable nodes.
    expect(find.bySemanticsLabel(RegExp('Decrease')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Increase')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('D4: cash on delivery exposes a checked state', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app(const CheckoutPage()));
    await tester.pumpAndSettle();

    final finder = find.bySemanticsLabel(RegExp('Cash on Delivery'));
    expect(finder, findsWidgets);
    final data = tester.getSemantics(finder.first).getSemanticsData();
    expect(
      data.hasFlag(SemanticsFlag.hasCheckedState),
      isTrue,
      reason: 'payment tile has no checked state (no aria-checked on web)',
    );
    expect(
      data.hasFlag(SemanticsFlag.isChecked),
      isTrue,
      reason: 'cash is the selected method but is not announced checked',
    );
    expect(
      data.hasFlag(SemanticsFlag.isInMutuallyExclusiveGroup),
      isTrue,
      reason: 'payment tile is not in a mutually exclusive (radio) group',
    );
    handle.dispose();
  });
}
