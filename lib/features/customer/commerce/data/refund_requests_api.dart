import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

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

/// The reason codes a refund row can carry, for the admin queue's labels.
String refundReasonLabel(AppLocalizations l10n, String code) => switch (code) {
  'missing_item' => l10n.refundReasonMissingItem,
  'wrong_item' => l10n.refundReasonWrongItem,
  'quality' => l10n.refundReasonQuality,
  'late' => l10n.refundReasonLate,
  'damaged' => l10n.refundReasonDamaged,
  _ => l10n.refundReasonOther,
};

/// The admin side of refunds, and nothing else.
///
/// 1124 removed the customer half of this file on purpose. As of the owner's
/// ruling a customer cannot ask for a return once the handoff has happened
/// (the delivery QR), and support settles those cases between themselves and
/// the shop. `request_refund` still exists on the server and refuses with
/// RETURN_AFTER_HANDOFF; there is deliberately no client method that calls it,
/// because a caller for a function that refuses is worse than no caller.
class RefundRequestsApi {
  RefundRequestsApi([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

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
}
