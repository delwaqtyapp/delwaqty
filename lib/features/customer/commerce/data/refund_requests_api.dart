import 'package:supabase_flutter/supabase_flutter.dart';

const refundReasonCodes = [
  'missing_item',
  'wrong_item',
  'quality',
  'late',
  'damaged',
  'other',
];

/// A refund_requests row as the customer sees it (RLS: own rows only).
/// kind 'return' is a cash return (724): the money comes back in cash, not
/// to the wallet, and cash_back is the goods price minus the return delivery.
class RefundRequest {
  const RefundRequest({
    required this.id,
    required this.orderId,
    required this.status,
    required this.amount,
    this.approvedAmount,
    this.reviewNote,
    this.kind = 'refund',
    this.goodsAmount,
    this.returnDeliveryFee,
    this.cashBack,
    this.cashHandedAt,
    this.conditionOk,
  });

  final String id;
  final String orderId;
  final String status; // pending | approved | rejected
  final num amount;
  final num? approvedAmount;
  final String? reviewNote;
  final String kind; // refund | return
  final num? goodsAmount;
  final num? returnDeliveryFee;
  final num? cashBack;
  final String? cashHandedAt;
  final bool? conditionOk;

  bool get isReturn => kind == 'return';
  bool get cashHanded => cashHandedAt != null;

  factory RefundRequest.fromRow(Map<String, dynamic> row) => RefundRequest(
    id: row['id'] as String,
    orderId: row['order_id'] as String,
    status: row['status'] as String,
    amount: row['amount'] as num,
    approvedAmount: row['approved_amount'] as num?,
    reviewNote: row['review_note'] as String?,
    kind: row['kind'] as String? ?? 'refund',
    goodsAmount: row['goods_amount'] as num?,
    returnDeliveryFee: row['return_delivery_fee'] as num?,
    cashBack: row['cash_back'] as num?,
    cashHandedAt: row['cash_handed_at'] as String?,
    conditionOk: row['condition_ok'] as bool?,
  );
}

/// Read-only verdict from order_return_eligibility (724): whether this order
/// can be returned for cash, and why not. The server is the authority; the
/// app only renders the verdict and the warning.
class ReturnEligibility {
  const ReturnEligibility({
    required this.eligible,
    required this.code,
    this.goodsAmount,
    this.deliveryFee,
  });

  final bool eligible;
  final String code; // OK | FOOD_OR_DRINK | NOT_CASH_ORDER | ...
  final num? goodsAmount;
  final num? deliveryFee;

  factory ReturnEligibility.fromMap(Map<String, dynamic> map) =>
      ReturnEligibility(
        eligible: map['eligible'] == true,
        code: (map['code'] as String?) ?? 'UNKNOWN',
        goodsAmount: map['goods_amount'] as num?,
        deliveryFee: map['delivery_fee'] as num?,
      );
}

/// Raised when an RPC answers `{ok:false, code}`.
class RefundException implements Exception {
  RefundException(this.code);
  final String code;
  @override
  String toString() => 'refund refused: $code';
}

/// Throws [RefundException] unless the RPC result says ok.
Map<String, dynamic> unwrapRefundResult(Object? res) {
  final map = Map<String, dynamic>.from(res as Map);
  if (map['ok'] != true) {
    throw RefundException((map['code'] as String?) ?? 'UNKNOWN');
  }
  return map;
}

class RefundRequestsApi {
  RefundRequestsApi([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// Latest request for an order, or null.
  Future<RefundRequest?> latestForOrder(String orderId) async {
    final rows = await _client
        .from('refund_requests')
        .select(
          'id,order_id,status,amount,approved_amount,review_note,kind,'
          'goods_amount,return_delivery_fee,cash_back,cash_handed_at,'
          'condition_ok',
        )
        .eq('order_id', orderId)
        .order('created_at', ascending: false)
        .limit(1);
    if (rows.isEmpty) return null;
    return RefundRequest.fromRow(Map<String, dynamic>.from(rows.first));
  }

  Future<void> request({
    required String orderId,
    required String reasonCode,
    String? details,
  }) async {
    final res = await _client.rpc(
      'request_refund',
      params: {
        'p_order_id': orderId,
        'p_reason_code': reasonCode,
        'p_details': details,
      },
    );
    unwrapRefundResult(res);
  }

  /// Whether this order can be returned for cash (724). The app calls this
  /// before offering a return, so a food/drink order never shows the button.
  Future<ReturnEligibility> returnEligibility(String orderId) async {
    final res = await _client.rpc(
      'order_return_eligibility',
      params: {'p_order_id': orderId},
    );
    return ReturnEligibility.fromMap(unwrapRefundResult(res));
  }

  /// Request a cash return (724): goods come back, cash comes back.
  Future<void> requestCashReturn({
    required String orderId,
    required String reasonCode,
    String? details,
  }) async {
    final res = await _client.rpc(
      'request_cash_return',
      params: {
        'p_order_id': orderId,
        'p_reason_code': reasonCode,
        'p_details': details,
      },
    );
    unwrapRefundResult(res);
  }

  /// Admin queue (needs the review_refund financial permission).
  Future<List<Map<String, dynamic>>> adminList({
    String status = 'pending',
  }) async {
    final res = await _client.rpc(
      'admin_list_refund_requests',
      params: {'p_status': status},
    );
    final map = unwrapRefundResult(res);
    return (map['requests'] as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> adminReview({
    required String requestId,
    required bool approve,
    String? note,
  }) async {
    final res = await _client.rpc(
      'admin_review_refund',
      params: {'p_request_id': requestId, 'p_approve': approve, 'p_note': note},
    );
    unwrapRefundResult(res);
  }

  /// Admin review of a cash return (724): approving needs the goods to be in
  /// good condition and the return delivery fee the customer bears.
  Future<Map<String, dynamic>> adminReviewCashReturn({
    required String requestId,
    required bool approve,
    String? note,
    bool? conditionOk,
    num? returnDeliveryFee,
  }) async {
    final res = await _client.rpc(
      'admin_review_cash_return',
      params: {
        'p_request_id': requestId,
        'p_approve': approve,
        'p_note': note,
        'p_condition_ok': conditionOk,
        'p_return_delivery_fee': returnDeliveryFee,
      },
    );
    return unwrapRefundResult(res);
  }

  /// Admin records that the cash was handed back to the customer (724).
  Future<void> confirmCashHanded({required String requestId}) async {
    final res = await _client.rpc(
      'confirm_cash_return_handed',
      params: {'p_request_id': requestId},
    );
    unwrapRefundResult(res);
  }
}
