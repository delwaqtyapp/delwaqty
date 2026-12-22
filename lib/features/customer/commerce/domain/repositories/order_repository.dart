import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';

abstract interface class OrderRepository {
  /// The customer's own orders, newest first.
  ///
  /// [statuses] narrows the query itself, not the rows on the way back: the
  /// twenty newest orders are twenty of the statuses asked for. A caller that
  /// filters in memory instead sees nothing older than the newest twenty of
  /// every status, which is how a stuck order from last week disappears behind
  /// a week of delivered ones. Null or empty keeps every status.
  Future<List<Order>> getOrders({
    Set<OrderStatus>? statuses,
    int limit = 20,
    int offset = 0,
  });
  Future<Order?> getOrderById(String id);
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
    // 672: set only for the stores of one multi-store checkout (flag on);
    // the server links the per-store orders and computes the +5 surcharge.
    String? checkoutGroupId,
    // 788: the person the captain calls at the door. NULL means "use my
    // profile", which the server does by itself.
    String? recipientName,
    String? recipientPhone,
  });
  Future<Order> cancelOrder({required String orderId, String? reason});
}
