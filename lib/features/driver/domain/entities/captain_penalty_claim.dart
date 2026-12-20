/// The captain's compensation claim from a merchant fine
/// (`captain_my_penalty_claims`). [amount] is the captain's share
/// (`captain_share`) as the server computed it — display only.
class CaptainPenaltyClaim {
  const CaptainPenaltyClaim({
    required this.id,
    required this.orderId,
    required this.kind,
    required this.amount,
    required this.currency,
    required this.state,
    required this.createdAt,
    this.executedAt,
    this.decidedAt,
    this.escalatedAt,
  });

  factory CaptainPenaltyClaim.fromJson(Map<String, dynamic> row) =>
      CaptainPenaltyClaim(
        id: row['id'] as String,
        orderId: row['order_id'] as String? ?? '',
        kind: row['kind'] as String? ?? '',
        amount: row['amount'] as num? ?? 0,
        currency: row['currency'] as String? ?? 'EGP',
        state: row['state'] as String? ?? '',
        createdAt: _parseTime(row['created_at']) ?? DateTime.now(),
        executedAt: _parseTime(row['executed_at']),
        decidedAt: _parseTime(row['decided_at']),
        escalatedAt: _parseTime(row['escalated_at']),
      );

  static DateTime? _parseTime(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toLocal() : null;

  final String id;
  final String orderId;
  final String kind;

  /// Captain share of the fine.
  final num amount;
  final String currency;
  final String state;
  final DateTime createdAt;
  final DateTime? executedAt;
  final DateTime? decidedAt;
  final DateTime? escalatedAt;
}
