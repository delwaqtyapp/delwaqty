import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/utils/row_parsing.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';

final supabaseOrderDataSourceProvider = Provider<SupabaseOrderDataSource>((
  ref,
) {
  return SupabaseOrderDataSource(
    ref.watch(supabaseClientProvider),
    ref.watch(loggerProvider),
  );
});

/// The database CHECK on orders.status stores
/// pending/confirmed/preparing/ready/delivering/delivered/cancelled, while
/// the Dart enum spells its shipped states pickedUp and inTransit (whose
/// .name values never appear in the database). Filtering with the raw enum
/// name therefore matched nothing; translate back to the DB vocabulary.
List<String> orderStatusDbValues(OrderStatus status) => switch (status) {
  OrderStatus.inTransit => const ['delivering'],
  OrderStatus.pickedUp => const ['picked_up'],
  _ => [status.name],
};

/// Maps a stored orders.status value onto the Dart enum. Fail-closed: an
/// unrecognized value becomes OrderStatus.preparing (not cancellable,
/// no refund/rating/delivered styling), never pending - mapping an
/// unknown status to pending would wrongly offer the customer a Cancel
/// button for an order the merchant may already be preparing.
OrderStatus parseOrderStatus(String status) {
  const dbToEnum = <String, OrderStatus>{
    'pending': OrderStatus.pending,
    'confirmed': OrderStatus.confirmed,
    'preparing': OrderStatus.preparing,
    'ready': OrderStatus.ready,
    'delivering': OrderStatus.inTransit,
    'picked_up': OrderStatus.pickedUp,
    'in_transit': OrderStatus.inTransit,
    'delivered': OrderStatus.delivered,
    'cancelled': OrderStatus.cancelled,
  };
  return dbToEnum[status] ?? OrderStatus.preparing;
}

class SupabaseOrderDataSource {
  SupabaseOrderDataSource(this._client, this._logger);

  final SupabaseClient _client;
  final AppLogger _logger;

  static const String _ordersTable = 'orders';
  static const String _itemsTable = 'order_items';

  String? get _userId => _client.auth.currentUser?.id;

  /// Throws [FormatException] when a required id is missing; list readers
  /// skip such rows via [parseListSafely] instead of failing the whole
  /// list (Area A finding 25). total_amount and created_at are required too.
  Order _fromRow(
    Map<String, dynamic> row, [
    List<Map<String, dynamic>>? items,
  ]) {
    final id = safeId(row, 'id');
    if (id == null) throw const FormatException('order row has no id');
    // total_amount and created_at drive money display and ordering; a row
    // without them is malformed, not a free order placed at the epoch.
    final rawTotal = row['total_amount'];
    final hasTotal =
        rawTotal is num ||
        (rawTotal is String && double.tryParse(rawTotal) != null);
    if (!hasTotal) {
      throw const FormatException('order row has no total_amount');
    }
    final createdAt = safeDateTime(row, 'created_at');
    if (createdAt == null) {
      throw const FormatException('order row has no created_at');
    }
    final orderItems = parseListSafely<OrderItem>(
      items ?? const [],
      (i) {
        final productId = safeId(i, 'product_id');
        if (productId == null) {
          throw const FormatException('order item has no product_id');
        }
        return OrderItem(
          productId: productId,
          productName: safeString(i, 'product_name'),
          variantName: i['variant_name'] as String?,
          quantity: safeInt(i, 'quantity', 1),
          unitPrice: safeDouble(i, 'unit_price'),
          totalPrice: safeDouble(i, 'total_price'),
        );
      },
      onBadRow: (e, bad) =>
          _logger.w('Skipping bad order item ${bad['product_id']}: $e'),
    );

    return Order(
      id: id,
      merchantId: safeString(row, 'merchant_id'),
      merchantName: row['merchant_name'] as String? ?? '',
      items: orderItems,
      // Migration 395: total_amount is now also net of the platform credit,
      // so add it back when deriving the goods subtotal.
      subtotal:
          safeDouble(row, 'total_amount') -
          safeDouble(row, 'delivery_fee') -
          safeDouble(row, 'tax') +
          safeDouble(row, 'discount') +
          safeDouble(row, 'platform_credit_applied'),
      deliveryFee: safeDouble(row, 'delivery_fee'),
      discount: safeDouble(row, 'discount'),
      total: safeDouble(row, 'total_amount'),
      status: _parseStatus(row['status'] as String? ?? ''),
      deliveryAddress: row['delivery_address'] as String?,
      paymentMethod: row['payment_method'] as String?,
      paymentStatus: _parsePaymentStatus(
        row['payment_status'] as String? ?? 'unpaid',
      ),
      paymentId: row['payment_id'] as String?,
      transactionId: row['transaction_id'] as String?,
      specialInstructions:
          row['special_instructions'] as String? ?? row['notes'] as String?,
      confirmedAt: safeDateTime(row, 'confirmed_at'),
      preparingAt: safeDateTime(row, 'preparing_at'),
      readyAt: safeDateTime(row, 'ready_at'),
      deliveredAt: safeDateTime(row, 'delivered_at'),
      cancelledAt: safeDateTime(row, 'cancelled_at'),
      cancellationReason: row['cancelled_reason'] as String?,
      createdAt: createdAt,
      updatedAt: safeDateTime(row, 'updated_at'),
    );
  }

  OrderStatus _parseStatus(String status) {
    final parsed = parseOrderStatus(status);
    // 'preparing' is the only known value that maps to preparing, so a
    // preparing result for anything else means the fallback fired.
    if (parsed == OrderStatus.preparing && status != 'preparing') {
      _logger.w('unknown order status "$status", failing closed to preparing');
    }
    return parsed;
  }

  PaymentStatus _parsePaymentStatus(String status) {
    return PaymentStatus.values.firstWhere(
      (s) => s.name == status,
      orElse: () => PaymentStatus.unpaid,
    );
  }

  Future<List<Order>> getOrders({
    OrderStatus? status,
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final userId = _userId;
      if (userId == null) return [];

      // One round trip: the item lines are embedded through the
      // order_items foreign key instead of one query per order (N+1).
      var query = _client
          .from(_ordersTable)
          .select('*, order_items(*)')
          .eq('user_id', userId);

      if (status != null) {
        query = query.inFilter('status', orderStatusDbValues(status));
      }

      final data = await query
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);

      // One bad row must not fail the whole list (Area A finding 25):
      // log it and return the good rows.
      final orders = parseListSafely<Order>(
        data as List,
        (rowMap) {
          final items = (rowMap['order_items'] as List<dynamic>? ?? const [])
              .map((i) => Map<String, dynamic>.from(i as Map))
              .toList();
          return _fromRow(rowMap, items);
        },
        onBadRow: (e, row) =>
            _logger.w('Skipping bad order row ${row['id']}: $e'),
      );
      return orders;
    } catch (e, stack) {
      _logger.e('Failed to get orders', e, stack);
      rethrow;
    }
  }

  Future<Order?> getOrderById(String id) async {
    try {
      final userId = _userId;
      if (userId == null) return null;

      // Scope by owner in the query as defence in depth: RLS already
      // filters, but an IDOR must not depend on a single control.
      final data = await _client
          .from(_ordersTable)
          .select('*, order_items(*)')
          .eq('id', id)
          .eq('user_id', userId)
          .maybeSingle();
      if (data == null) return null;

      final items = (data['order_items'] as List<dynamic>? ?? const [])
          .map((i) => Map<String, dynamic>.from(i as Map))
          .toList();
      try {
        return _fromRow(data, items);
      } catch (e) {
        // Single-row read: a bad row returns null + log, not a throw (25).
        _logger.w('Skipping bad order row $id: $e');
        return null;
      }
    } catch (e, stack) {
      _logger.e('Failed to get order: $id', e, stack);
      rethrow;
    }
  }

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
    // 672: links the per-store orders of one multi-store checkout. NULL on
    // a single-store checkout; the server only reads it when the
    // multi_store_cart flag is on and owns every rule around it.
    String? checkoutGroupId,
    // 788: the delivery's recipient. Only sent when the customer actually
    // typed one, which only happens after the server asked for it - so a
    // server without 788 never sees an unknown parameter.
    String? recipientName,
    String? recipientPhone,
    // 1012: the total the checkout screen showed for this store. Sent only when
    // the client can state it exactly; the server refuses the order when its own
    // total disagrees, before anything is charged.
    double? expectedTotal,
  }) async {
    try {
      if (_userId == null) throw Exception('User not authenticated');

      // Server-side checkout (migration 157): prices, fee and coupon discount
      // are computed from the database; the client only sends item ids/qtys.
      final res = await _rpcCreateOrder({
        'p_merchant_id': merchantId,
        'p_items': items
            .map(
              (ci) => {
                'product_id': ci.productId,
                'quantity': ci.quantity,
                if (ci.modifierOptionIds.isNotEmpty)
                  'modifier_option_ids': ci.modifierOptionIds,
              },
            )
            .toList(),
        'p_delivery_address': deliveryAddress,
        'p_delivery_latitude': deliveryLatitude,
        'p_delivery_longitude': deliveryLongitude,
        'p_payment_method': paymentMethod ?? 'cash',
        'p_coupon_code': couponCode,
        'p_special_instructions': specialInstructions,
        'p_idempotency_key': idempotencyKey,
        // Only sent when set: a pre-672 server knows no such parameter
        // and would fail the whole call. It is set only when the flag
        // RPC answered true, which itself requires 672.
        if (checkoutGroupId != null) 'p_checkout_group_id': checkoutGroupId,
        if (recipientName != null) 'p_recipient_name': recipientName,
        if (recipientPhone != null) 'p_recipient_phone': recipientPhone,
        // 1012: the number the customer saw. A pre-1012 server knows no such
        // parameter, so this is only sent when the client has one to state.
        if (expectedTotal != null) 'p_expected_total': expectedTotal,
      });
      final map = Map<String, dynamic>.from(res as Map);
      if (map['ok'] != true) {
        throw Exception('create_order failed: ${map['code'] ?? map}');
      }
      final orderId = map['order_id'] as String;
      return getOrderById(orderId).then((order) {
        if (order == null) throw Exception('order $orderId not readable');
        return order;
      });
    } catch (e, stack) {
      _logger.e('Failed to create order', e, stack);
      rethrow;
    }
  }

  /// create_order, with the expected total when the caller has one.
  ///
  /// 1012 adds p_expected_total to the function. A database that has not been
  /// migrated yet has only the eleven-argument form, and PostgREST refuses the
  /// whole call when it is handed a parameter the function does not take - so
  /// an app build that sends the total would block checkout on every server
  /// behind the migration, including after a rollback. The guard is an
  /// addition, not a dependency: when the server answers that no such function
  /// exists, the order is placed the way every earlier build placed it. The
  /// first call never reached the function, so nothing was created twice.
  Future<dynamic> _rpcCreateOrder(Map<String, dynamic> params) async {
    try {
      return await _client.rpc('create_order', params: params);
    } on PostgrestException catch (e) {
      final saysNoSuchFunction =
          e.code == 'PGRST202' ||
          e.message.contains('Could not find the function');
      if (!saysNoSuchFunction ||
          !e.message.contains('create_order') ||
          !params.containsKey('p_expected_total')) {
        rethrow;
      }
      final retry = Map<String, dynamic>.from(params);
      retry.remove('p_expected_total');
      return await _client.rpc('create_order', params: retry);
    }
  }

  Future<Order> cancelOrder({required String orderId, String? reason}) async {
    try {
      // Guarded RPC path (direct updates are frozen by the 151 lockdown).
      final res = await _client.rpc(
        'cancel_order',
        params: {'p_order_id': orderId, 'p_reason': reason},
      );
      final map = Map<String, dynamic>.from(res as Map);
      if (map['ok'] != true) {
        throw Exception('cancel_order refused: ${map['code'] ?? map}');
      }
      final order = await getOrderById(orderId);
      if (order == null) throw Exception('order $orderId not readable');
      return order;
    } catch (e, stack) {
      _logger.e('Failed to cancel order: $orderId', e, stack);
      rethrow;
    }
  }
}
