/// A captain-arrival cancellation fine charged to the merchant
/// (`merchant_penalties`, #1899 + ack-timeout escalation).
///
/// States: `pending_ack` (waiting for the merchant to confirm or object
/// before [ackDeadlineAt]), `disputed` (objection under admin review),
/// `escalated` (deadline passed with no ack and no objection — admin
/// review), `outstanding`, `collected`, `rejected`, `waived`.
///
/// Display only: the client never computes money. [amount] is the server
/// figure, rendered through `formatMoney`.
class MerchantPenalty {
  const MerchantPenalty({
    required this.id,
    required this.orderId,
    required this.kind,
    required this.amount,
    required this.currency,
    required this.state,
    required this.createdAt,
    this.reason,
    this.objectedAt,
    this.executedAt,
    this.decidedAt,
    this.ackDeadlineAt,
    this.escalatedAt,
  });

  factory MerchantPenalty.fromJson(Map<String, dynamic> row) => MerchantPenalty(
    id: row['id'] as String,
    orderId: row['order_id'] as String? ?? '',
    kind: row['kind'] as String? ?? '',
    amount: row['amount'] as num? ?? 0,
    currency: row['currency'] as String? ?? 'EGP',
    state: row['state'] as String? ?? '',
    reason: row['reason'] as String?,
    createdAt: _parseTime(row['created_at']) ?? DateTime.now(),
    objectedAt: _parseTime(row['objected_at']),
    executedAt: _parseTime(row['executed_at']),
    decidedAt: _parseTime(row['decided_at']),
    ackDeadlineAt: _parseTime(row['ack_deadline_at']),
    escalatedAt: _parseTime(row['escalated_at']),
  );

  static DateTime? _parseTime(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toLocal() : null;

  final String id;
  final String orderId;
  final String kind;
  final num amount;
  final String currency;
  final String state;
  final String? reason;
  final DateTime createdAt;
  final DateTime? objectedAt;
  final DateTime? executedAt;
  final DateTime? decidedAt;
  final DateTime? ackDeadlineAt;
  final DateTime? escalatedAt;

  bool get isPendingAck => state == 'pending_ack';
  bool get isEscalated => state == 'escalated';

  /// Time left to confirm or object, or null when no deadline applies.
  /// Negative when the deadline has passed but the server has not yet
  /// escalated the row.
  Duration? remainingAckTime(DateTime now) {
    final deadline = ackDeadlineAt;
    if (!isPendingAck || deadline == null) return null;
    return deadline.difference(now);
  }
}

/// Outcome of an ack/object RPC: the server's machine [code], kept as a
/// code so the UI maps it to a localized sentence (never a raw payload).
class MerchantPenaltyActionResult {
  const MerchantPenaltyActionResult({required this.ok, required this.code});

  factory MerchantPenaltyActionResult.fromJson(Object? value) {
    if (value is! Map) {
      return const MerchantPenaltyActionResult(
        ok: false,
        code: 'INVALID_RESPONSE',
      );
    }
    final map = Map<String, dynamic>.from(value);
    return MerchantPenaltyActionResult(
      ok: map['ok'] == true,
      code: map['code'] as String? ?? 'UNKNOWN',
    );
  }

  final bool ok;
  final String code;
}
