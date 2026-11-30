import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contains only the machine code, never a payee or an RPC payload.
class DirectPaymentException implements Exception {
  const DirectPaymentException(this.code);
  final String code;
  @override
  String toString() => 'DirectPaymentException($code)';
}

Map<String, dynamic> directResult(Object? value) {
  if (value is! Map) throw const DirectPaymentException('INVALID_RESPONSE');
  final result = Map<String, dynamic>.from(value);
  if (result['ok'] != true) {
    throw DirectPaymentException(result['code'] as String? ?? 'UNKNOWN');
  }
  return result;
}

class DirectMethod {
  const DirectMethod({
    required this.id,
    required this.kind,
    required this.masked,
    this.label,
  });
  factory DirectMethod.fromJson(Map<String, dynamic> row) => DirectMethod(
    id: row['id'] as String,
    kind: row['kind'] as String,
    masked: row['payee_masked'] as String,
    label: row['label'] as String?,
  );
  final String id, kind, masked;
  final String? label;
}

class DirectMethods {
  const DirectMethods({required this.enabled, required this.methods});
  factory DirectMethods.fromJson(Map<String, dynamic> row) => DirectMethods(
    enabled: row['direct_enabled'] as bool,
    methods: (row['methods'] as List)
        .map((e) => DirectMethod.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(growable: false),
  );
  final bool enabled;
  final List<DirectMethod> methods;
}

class DirectFeeDue {
  const DirectFeeDue({
    required this.orderId,
    required this.orderRef,
    required this.amount,
    required this.currency,
    required this.status,
    required this.dueAt,
  });
  factory DirectFeeDue.fromJson(Map<String, dynamic> row) => DirectFeeDue(
    orderId: row['order_id'] as String,
    orderRef: row['order_ref'] as String,
    amount: row['amount'] as num,
    currency: row['currency'] as String,
    status: row['status'] as String,
    dueAt: DateTime.parse(row['due_at'] as String),
  );
  final String orderId, orderRef, currency, status;
  final num amount;
  final DateTime dueAt;
}

typedef DirectRpc = Future<Object?> Function(
  String name,
  Map<String, dynamic> params,
);
final directPaymentsApiProvider = Provider<DirectPaymentsApi>(
  (ref) => DirectPaymentsApi(),
);

/// No payees are persisted, logged, or cached by this adapter.
class DirectPaymentsApi {
  DirectPaymentsApi({DirectRpc? call})
    : _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params));
  final DirectRpc _call;
  Future<Map<String, dynamic>> _rpc(
    String name,
    Map<String, dynamic> params,
  ) async => directResult(await _call(name, params));
  Future<DirectMethods> methods({String? merchantId}) async =>
      DirectMethods.fromJson(
        await _rpc('merchant_list_payment_methods', {
          'p_merchant_id': merchantId,
        }),
      );
  Future<void> addMethod(
    String kind,
    String payee,
    String? label, {
    String? merchantId,
  }) async {
    await _rpc('merchant_set_payment_method', {
      'p_kind': kind,
      'p_payee': payee.trim(),
      'p_label': label,
      'p_merchant_id': merchantId,
    });
  }

  Future<void> removeMethod(String id) async {
    await _rpc('merchant_remove_payment_method', {'p_id': id});
  }

  Future<void> setEnabled(bool enabled, {String? merchantId}) async {
    await _rpc('merchant_set_direct_enabled', {
      'p_enabled': enabled,
      'p_merchant_id': merchantId,
    });
  }

  Future<Map<String, dynamic>> getOrder(String id) =>
      _rpc('direct_payment_context', {'p_order_id': id});
  Future<List<String>> driverOrders() async {
    final row = await _rpc('driver_direct_orders', {});
    return (row['orders'] as List)
        .map((e) => (e as Map)['order_id'] as String)
        .toList(growable: false);
  }

  Future<void> start(String id, String methodId) async {
    await _rpc('start_direct_payment', {
      'p_order_id': id,
      'p_method_id': methodId,
    });
  }

  Future<void> proposeFee(String id, num fee) async {
    await _rpc('merchant_propose_delivery_fee', {
      'p_order_id': id,
      'p_fee': fee,
    });
  }

  Future<void> driverRespond(String id, bool accept) async {
    await _rpc('driver_respond_delivery_fee', {
      'p_order_id': id,
      'p_accept': accept,
    });
  }

  Future<Map<String, dynamic>> customerRespond(String id, bool accept) => _rpc(
    'customer_respond_delivery_total',
    {'p_order_id': id, 'p_accept': accept},
  );
  Future<void> respondQuote(
    String id, {
    required String actor,
    required bool accept,
    required String quoteId,
    required num fee,
    num? total,
  }) async {
    await _rpc('respond_direct_quote', {
      'p_order_id': id,
      'p_actor': actor,
      'p_accept': accept,
      'p_quote_id': quoteId,
      'p_expected_fee': fee,
      'p_expected_total': total,
    });
  }

  Future<Map<String, dynamic>> payee(String id) =>
      _rpc('direct_payment_payee', {'p_order_id': id});
  Future<void> markPaid(String id) async {
    await _rpc('customer_mark_paid', {'p_order_id': id});
  }

  Future<void> confirmReceived(String id) async {
    await _rpc('merchant_confirm_payment_received', {'p_order_id': id});
  }

  Future<void> reportNotReceived(String id) async {
    await _rpc('merchant_report_payment_not_received', {'p_order_id': id});
  }

  Future<List<DirectFeeDue>> dues({String? merchantId}) async {
    final row = await _rpc('merchant_list_fee_dues', {
      'p_merchant_id': merchantId,
    });
    return (row['dues'] as List)
        .map((e) => DirectFeeDue.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(growable: false);
  }

  Future<void> markDuePaid(String id) async {
    await _rpc('merchant_mark_fee_due_paid', {'p_order_id': id});
  }

  Future<void> resolveDispute(String id, String outcome) async {
    await _rpc('owner_resolve_direct_dispute', {
      'p_order_id': id,
      'p_outcome': outcome,
    });
  }

  Future<void> resolveDue(String id, String outcome) async {
    await _rpc('owner_resolve_fee_due', {
      'p_order_id': id,
      'p_outcome': outcome,
    });
  }

  Future<void> setLimits(
    num min,
    num max, {
    int? confirmMinutes,
    int? quoteMinutes,
  }) async {
    await _rpc('owner_set_direct_payment_limits', {
      'p_fee_min': min,
      'p_fee_max': max,
      'p_confirm_minutes': confirmMinutes,
      'p_quote_ttl_minutes': quoteMinutes,
    });
  }

  Future<void> setLive(bool live) async {
    await _rpc('owner_set_direct_payment_live', {'p_live': live});
  }
}
