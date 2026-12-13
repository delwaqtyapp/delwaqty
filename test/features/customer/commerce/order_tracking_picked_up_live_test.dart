import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// A status change made by the captain (ready -> pickedUp) must reach the
/// customer watching the tracking page on its own: the page polls while the
/// order is non-terminal, so no pull-to-refresh / reload is needed for the
/// pickedUp state to show.
void main() {
  testWidgets('pickedUp shows on tracking page without a manual reload', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _MutableOrderRepository(status: OrderStatus.ready);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          orderRepositoryProvider.overrideWithValue(repo),
          orderDeliveryRideProvider.overrideWith(
            (ref, orderId) => Stream<OrderDeliveryRide?>.value(null),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const OrderTrackingPage(orderId: 'o1'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Header shows the ready state (its unique status icon) and the order
    // was fetched exactly once so far.
    expect(find.byIcon(Icons.done_all_rounded), findsOneWidget);
    expect(repo.calls, 1);

    // The captain picks the order up. Nobody touches the page: advancing
    // past the 15s live-refresh poll must refetch and repaint pickedUp.
    repo.status = OrderStatus.pickedUp;
    await tester.pump(const Duration(seconds: 16));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(repo.calls, greaterThanOrEqualTo(2));
    expect(find.byIcon(Icons.done_all_rounded), findsNothing);
    expect(find.text('في الطريق'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Dispose the page so its periodic poll timer is cancelled.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
  });
}

class _MutableOrderRepository implements OrderRepository {
  _MutableOrderRepository({required this.status});

  OrderStatus status;
  int calls = 0;

  @override
  Future<Order?> getOrderById(String id) async {
    calls++;
    return Order(
      id: 'o1',
      merchantId: 'm1',
      merchantName: 'مطعم الاختبار',
      items: const [
        OrderItem(
          productId: 'p1',
          productName: 'وجبة دجاج',
          quantity: 1,
          unitPrice: 100.0,
          totalPrice: 100.0,
        ),
      ],
      subtotal: 100.0,
      deliveryFee: 15.0,
      total: 115.0,
      status: status,
      createdAt: DateTime(2026, 1, 1),
    );
  }

  @override
  Future<List<Order>> getOrders({
    OrderStatus? status,
    int limit = 20,
    int offset = 0,
  }) async => const [];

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
