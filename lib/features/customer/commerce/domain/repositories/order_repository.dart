import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';

abstract interface class OrderRepository {
  Future<List<Order>> getOrders({
    OrderStatus? status,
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
    // 1268: the total this store's checkout showed the customer. The server
    // still prices the order and refuses it when its own total disagrees, so a
    // stale button price cannot charge a number the customer never saw. NULL
    // means "do not check" - the multi-store path sends nothing because its
    // displayed figure carries the server's +5 surcharge and the client cannot
    // mirror that exactly yet.
    double? expectedTotal,
  });
  Future<Order> cancelOrder({required String orderId, String? reason});
}
