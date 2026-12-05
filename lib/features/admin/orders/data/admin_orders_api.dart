import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/orders/domain/entities/admin_order.dart';

/// The result of an admin action RPC. The RPCs answer `{ok: false, code: ...}`
/// for a business refusal (never an exception), so the screen can show the
/// reason in the admin's language instead of a raw error.
class AdminActionResult {
  const AdminActionResult({
    required this.ok,
    required this.code,
    this.raw = const <String, dynamic>{},
  });

  final bool ok;
  final String code;
  final Map<String, dynamic> raw;

  String? get rideId => raw['ride_id'] as String?;
  String? get driverName => raw['driver_name'] as String?;
}

/// Raised when the call itself fails (permission error from RLS, network, a
/// missing function). Business refusals come back as [AdminActionResult].
class AdminOrdersException implements Exception {
  const AdminOrdersException(this.message);

  final String message;

  @override
  String toString() => 'AdminOrdersException: $message';
}

/// Thin client for the migration-813 RPCs: admin_order_list,
/// admin_order_detail, admin_force_cancel_order,
/// admin_reassign_order_delivery and admin_order_delivery_offers.
class AdminOrdersApi {
  AdminOrdersApi(this._client);

  final SupabaseClient _client;

  Future<AdminOrderPage> listOrders({
    String? status,
    DateTime? from,
    DateTime? to,
    String? merchantId,
    String? customerId,
    String? regionId,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final res = await _client.rpc<dynamic>(
        'admin_order_list',
        params: <String, dynamic>{
          'p_status': status,
          'p_from': from?.toUtc().toIso8601String(),
          'p_to': to?.toUtc().toIso8601String(),
          'p_merchant_id': merchantId,
          'p_customer_id': customerId,
          'p_region_id': regionId,
          'p_search': (search == null || search.trim().isEmpty)
              ? null
              : search.trim(),
          'p_limit': limit,
          'p_offset': offset,
        },
      );
      final map = _asMap(res);
      if (map['ok'] != true) {
        throw AdminOrdersException('list failed: ${map['code']}');
      }
      return AdminOrderPage.fromJson(map);
    } on PostgrestException catch (e) {
      throw AdminOrdersException(e.message);
    }
  }

  Future<AdminOrderDetail?> orderDetail(String orderId) async {
    try {
      final res = await _client.rpc<dynamic>(
        'admin_order_detail',
        params: <String, dynamic>{'p_order_id': orderId},
      );
      final map = _asMap(res);
      if (map['ok'] != true) {
        // NOT_FOUND covers both "no such order" and "outside your scope"; the
        // screen must not tell them apart.
        return null;
      }
      return AdminOrderDetail.fromJson(map);
    } on PostgrestException catch (e) {
      throw AdminOrdersException(e.message);
    }
  }

  Future<AdminActionResult> forceCancel({
    required String orderId,
    required String reason,
  }) async {
    return _action('admin_force_cancel_order', <String, dynamic>{
      'p_order_id': orderId,
      'p_reason': reason,
    });
  }

  Future<AdminActionResult> reassign({
    required String orderId,
    required String driverId,
    required String reason,
  }) async {
    return _action('admin_reassign_order_delivery', <String, dynamic>{
      'p_order_id': orderId,
      'p_driver_id': driverId,
      'p_reason': reason,
    });
  }

  Future<List<AdminDeliveryOffer>> offers(String orderId) async {
    try {
      final res = await _client.rpc<dynamic>(
        'admin_order_delivery_offers',
        params: <String, dynamic>{'p_order_id': orderId},
      );
      final list = res as List<dynamic>? ?? const <dynamic>[];
      return list
          .whereType<Map<String, dynamic>>()
          .map(AdminDeliveryOffer.fromJson)
          .toList(growable: false);
    } on PostgrestException catch (e) {
      throw AdminOrdersException(e.message);
    }
  }

  Future<AdminActionResult> _action(
    String fn,
    Map<String, dynamic> params,
  ) async {
    try {
      final res = await _client.rpc<dynamic>(fn, params: params);
      final map = _asMap(res);
      return AdminActionResult(
        ok: map['ok'] == true,
        code:
            (map['code'] as String?) ?? (map['ok'] == true ? 'OK' : 'UNKNOWN'),
        raw: map,
      );
    } on PostgrestException catch (e) {
      throw AdminOrdersException(e.message);
    }
  }

  Map<String, dynamic> _asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.map((k, v) => MapEntry(k.toString(), v));
    return const <String, dynamic>{};
  }
}
