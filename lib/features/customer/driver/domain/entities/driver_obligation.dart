/// One open (or settled) amount a captain owes the platform, read live from
/// get_my_driver_obligations (678). Never written from the app.
class DriverObligation {
  const DriverObligation({
    required this.id,
    required this.kind,
    required this.amount,
    required this.currency,
    required this.owedTo,
    required this.status,
    required this.dueAt,
    required this.createdAt,
    this.orderId,
    this.rideId,
    this.settlementCode,
    this.settledAt,
  });

  factory DriverObligation.fromJson(Map<String, dynamic> row) =>
      DriverObligation(
        id: row['id'] as String? ?? '',
        kind: row['kind'] as String? ?? '',
        amount: (row['amount'] as num? ?? 0).toDouble(),
        currency: row['currency'] as String? ?? 'EGP',
        owedTo: row['owed_to'] as String? ?? '',
        status: row['status'] as String? ?? '',
        dueAt: DateTime.parse(row['due_at'] as String),
        createdAt: DateTime.parse(row['created_at'] as String),
        orderId: row['order_id'] as String?,
        rideId: row['ride_id'] as String?,
        settlementCode: row['settlement_code'] as String?,
        settledAt: row['settled_at'] == null
            ? null
            : DateTime.parse(row['settled_at'] as String),
      );

  final String id;
  final String kind;
  final double amount;
  final String currency;
  final String owedTo;
  final String status;
  final DateTime dueAt;
  final DateTime createdAt;
  final String? orderId;
  final String? rideId;
  final String? settlementCode;
  final DateTime? settledAt;

  bool get isOverdue => status == 'open' && dueAt.isBefore(DateTime.now());
}
