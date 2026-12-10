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
class RefundRequest {
  const RefundRequest({
    required this.id,
    required this.orderId,
    required this.status,
    required this.amount,
    this.approvedAmount,
    this.reviewNote,
    this.obligationKind,
  });

  final String id;
  final String orderId;
  final String status; // pending | approved | rejected
  final num amount;
  final num? approvedAmount;
  final String? reviewNote;

  /// 978: set when the platform filed this row itself (a cancellation refund it
  /// owes). Null means the customer asked, and the row is waiting for review.
  final String? obligationKind;

  /// A row the platform filed, rather than one the customer asked for.
  bool get isPlatformObligation => obligationKind != null;

  factory RefundRequest.fromRow(Map<String, dynamic> row) => RefundRequest(
    id: row['id'] as String,
    orderId: row['order_id'] as String,
    status: row['status'] as String,
    amount: row['amount'] as num,
    approvedAmount: row['approved_amount'] as num?,
    reviewNote: row['review_note'] as String?,
    obligationKind: row['obligation_kind'] as String?,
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

  /// The columns every backend has.
  static const _baseColumns =
      'id,order_id,status,amount,approved_amount,review_note';

  /// Latest request for an order, or null.
  ///
  /// `obligation_kind` arrives with 978, so a backend that has not run it does
  /// not have the column - and a select that names one missing column fails for
  /// the whole row, not just the field. That failure used to disappear into the
  /// screen: the customer saw no refund line at all, on exactly the orders where
  /// the platform owes money (a cancelled paid order). The column is optional at
  /// runtime even though the schema requires it, so the read asks for it and
  /// falls back to the row without it. `isPlatformObligation` then reads false and
  /// a pending row says it is under review - which is what a backend that cannot
  /// tell us the kind can honestly support.
  ///
  /// Every other failure is rethrown. A query that breaks must not render as a
  /// screen with no refund line, because that is indistinguishable from a
  /// customer who is owed nothing.
  Future<RefundRequest?> latestForOrder(String orderId) async {
    try {
      return await _latest(orderId, '$_baseColumns,obligation_kind');
    } on PostgrestException catch (e) {
      // 42703: the column does not exist. PGRST204: the API's schema cache has
      // not picked it up yet. Both mean this backend predates 978.
      if (e.code != '42703' && e.code != 'PGRST204') rethrow;
      return _latest(orderId, _baseColumns);
    }
  }

  Future<RefundRequest?> _latest(String orderId, String columns) async {
    final rows = await _client
        .from('refund_requests')
        .select(columns)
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

  /// The signed-in user's id, for screens that must not offer a button the server
  /// will refuse anyway (the second approver on a withdrawal).
  String? get currentUserId => _client.auth.currentUser?.id;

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

  /// Ask to withdraw an obligation the platform filed. 1005: this is not a
  /// rejection - the row survives, the reason is kept, and a different admin has to
  /// confirm it.
  Future<void> requestObligationCancel({
    required String requestId,
    required String reason,
  }) async {
    final res = await _client.rpc(
      'admin_request_refund_obligation_cancel',
      params: {'p_request_id': requestId, 'p_reason': reason},
    );
    unwrapRefundResult(res);
  }

  /// Confirm a withdrawal another admin asked for. The server refuses the requester
  /// and anyone without settlement authority in the order's region.
  Future<void> confirmObligationCancel({required String requestId}) async {
    final res = await _client.rpc(
      'admin_confirm_refund_obligation_cancel',
      params: {'p_request_id': requestId},
    );
    unwrapRefundResult(res);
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
}
