/// One `merchant_penalties` row on the admin review surface
/// (`admin_list_merchant_penalties`).
///
/// The review queue is `disputed` (merchant objected) + `escalated`
/// (ack deadline passed with no ack and no objection). [escalationEvidence]
/// is the server's jsonb snapshot of why the row escalated; the client
/// only renders it, never interprets money from it.
class AdminMerchantPenalty {
  const AdminMerchantPenalty({
    required this.id,
    required this.state,
    required this.amount,
    required this.captainShare,
    required this.platformShare,
    required this.createdAt,
    this.orderId,
    this.merchantName,
    this.reason,
    this.acceptedDistanceKm,
    this.arrivalDistanceM,
    this.currency = 'EGP',
    this.objectionNote,
    this.objectedAt,
    this.ackDeadlineAt,
    this.escalatedAt,
    this.escalationEvidence,
  });

  factory AdminMerchantPenalty.fromJson(Map<String, dynamic> row) =>
      AdminMerchantPenalty(
        id: row['id'] as String,
        orderId: row['order_id'] as String?,
        merchantName: row['merchant_name'] as String?,
        reason: row['reason'] as String?,
        acceptedDistanceKm: row['accepted_distance_km'] as num?,
        arrivalDistanceM: row['arrival_distance_m'] as num?,
        state: row['state'] as String? ?? '',
        amount: row['amount'] as num? ?? 0,
        captainShare: row['captain_share'] as num? ?? 0,
        platformShare: row['platform_share'] as num? ?? 0,
        currency: row['currency'] as String? ?? 'EGP',
        objectionNote: row['objection_note'] as String?,
        objectedAt: _parseTime(row['objected_at']),
        createdAt: _parseTime(row['created_at']) ?? DateTime.now(),
        ackDeadlineAt: _parseTime(row['ack_deadline_at']),
        escalatedAt: _parseTime(row['escalated_at']),
        escalationEvidence: row['escalation_evidence'] is Map
            ? Map<String, dynamic>.from(row['escalation_evidence'] as Map)
            : null,
      );

  static DateTime? _parseTime(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toLocal() : null;

  final String id;
  final String? orderId;
  final String? merchantName;
  final String? reason;
  final num? acceptedDistanceKm;
  final num? arrivalDistanceM;
  final String state;
  final num amount;
  final num captainShare;
  final num platformShare;
  final String currency;
  final String? objectionNote;
  final DateTime? objectedAt;
  final DateTime createdAt;
  final DateTime? ackDeadlineAt;
  final DateTime? escalatedAt;
  final Map<String, dynamic>? escalationEvidence;

  bool get isEscalated => state == 'escalated';
  bool get isDisputed => state == 'disputed';
}
