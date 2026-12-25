import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;

import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/orders_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/price_tag.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// What the customer reads on screen, not what the formatter would return:
/// every assertion here is the rendered string inside a widget.
void main() {
  Future<void> pumpPage(
    WidgetTester tester,
    Widget home, {
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: home,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('a price on a product card', () {
    testWidgets('12.50 reads 12.50, not 13', (tester) async {
      await pumpPage(
        tester,
        const Scaffold(body: Center(child: PriceTag(price: 12.5))),
      );
      expect(find.text('12.50 ج.م'), findsOneWidget);
      expect(find.text('13 ج.م'), findsNothing);
    });

    testWidgets('the struck-through original price keeps its piastres', (
      tester,
    ) async {
      await pumpPage(
        tester,
        const Scaffold(
          body: Center(child: PriceTag(price: 12.5, originalPrice: 15.75)),
        ),
      );
      expect(find.text('12.50 ج.م'), findsOneWidget);
      expect(find.text('15.75'), findsOneWidget);
      // Being on screen is not enough. Without the strike the original reads
      // as a second price rather than a comparison, and a regression that
      // dropped the decoration would pass the two assertions above.
      final Text struck = tester.widget<Text>(find.text('15.75'));
      expect(
        struck.style?.decoration,
        TextDecoration.lineThrough,
        reason: 'the original price must read as a comparison, not a price',
      );
    });
  });

  group('the order total on the orders list', () {
    testWidgets('a server total of 240.50 reads 240.50, not 241', (
      tester,
    ) async {
      await pumpPage(
        tester,
        const Scaffold(body: OrdersPage()),
        overrides: [
          authStateProvider.overrideWith(_SignedInAuth.new),
          orderRepositoryProvider.overrideWithValue(
            _FakeOrderRepository(orders: [_order(240.5)]),
          ),
        ],
      );
      expect(find.text('240.50 ج.م'), findsOneWidget);
      expect(find.text('241 ج.م'), findsNothing);
    });
  });
}

class _SignedInAuth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: 'customer-1',
      email: 'test@example.com',
      createdAt: DateTime(2026, 1, 1),
    ),
  );
}

/// The line, the subtotal, the fee and the total are four different numbers on
/// purpose. A fixture where they all equal `total` cannot tell which one the
/// screen read, so the assertion would pass while proving nothing about the
/// order total.
Order _order(double total) {
  const double deliveryFee = 40.5;
  final double goods = total - deliveryFee;
  return Order(
    id: 'o1',
    merchantId: 'm1',
    merchantName: 'مطعم الاختبار',
    items: [
      OrderItem(
        productId: 'p1',
        productName: 'وجبة الاختبار',
        quantity: 2,
        unitPrice: goods / 2,
        totalPrice: goods,
      ),
    ],
    subtotal: goods,
    deliveryFee: deliveryFee,
    total: total,
    status: OrderStatus.preparing,
    createdAt: DateTime(2026, 1, 1),
  );
}

class _FakeOrderRepository implements OrderRepository {
  _FakeOrderRepository({this.order, this.orders = const []});

  final Order? order;
  final List<Order> orders;

  @override
  Future<Order?> getOrderById(String id) async => order;

  @override
  Future<List<Order>> getOrders({
    Set<OrderStatus>? statuses,
    int limit = 20,
    int offset = 0,
  }) async => orders;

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
  Future<Order> cancelOrder({required String orderId, String? reason}) =>
      throw UnimplementedError();
}
