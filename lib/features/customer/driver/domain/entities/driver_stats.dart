class DriverStats {
  const DriverStats({
    required this.todayRides,
    required this.todayEarnings,
    required this.weekEarnings,
    required this.balance,
    required this.pendingWithdrawals,
    required this.totalTrips,
    required this.rating,
    required this.acceptanceRate,
    required this.currency,
  });

  final int todayRides;
  final double todayEarnings;
  final double weekEarnings;
  final double balance;
  final double pendingWithdrawals;
  final int totalTrips;
  final double rating;
  final double acceptanceRate;
  final String currency;

  static const empty = DriverStats(
    todayRides: 0,
    todayEarnings: 0,
    weekEarnings: 0,
    balance: 0,
    pendingWithdrawals: 0,
    totalTrips: 0,
    rating: 0,
    acceptanceRate: 100,
    currency: 'EGP',
  );
}

class DriverEarning {
  const DriverEarning({
    required this.id,
    required this.type,
    required this.amount,
    required this.currency,
    this.rideId,
    this.description,
    required this.createdAt,
  });

  final String id;
  final String type;
  final double amount;
  final String currency;
  final String? rideId;
  final String? description;
  final DateTime createdAt;
}

/// One open amount a captain owes (migration 718), read live from
/// get_driver_obligations_summary. Never written from the app; settlement
/// goes through driver_confirm_settlement (captain, with the admin's code)
/// or merchant_confirm_obligation_paid (merchant). The shape mirrors the
/// r4-cap05 DriverObligation (#544) under a different name so the two
/// surfaces do not collide; a rebase can unify them if #544 merges first.
class DriverObligationEntry {
  const DriverObligationEntry({
    required this.id,
    required this.kind,
    required this.amount,
    required this.currency,
    required this.owedTo,
    required this.status,
    required this.dueAt,
    required this.createdAt,
    this.merchantId,
    this.rideId,
    this.orderId,
  });

  factory DriverObligationEntry.fromJson(Map<String, dynamic> row) =>
      DriverObligationEntry(
        id: row['id'] as String? ?? '',
        kind: row['kind'] as String? ?? '',
        amount: (row['amount'] as num? ?? 0).toDouble(),
        currency: row['currency'] as String? ?? 'EGP',
        owedTo: row['owed_to'] as String? ?? '',
        status: row['status'] as String? ?? '',
        dueAt: DateTime.parse(row['due_at'] as String),
        createdAt: DateTime.parse(row['created_at'] as String),
        merchantId: row['merchant_id'] as String?,
        rideId: row['ride_id'] as String?,
        orderId: row['order_id'] as String?,
      );

  final String id;
  final String kind;
  final double amount;
  final String currency;
  final String owedTo;
  final String status;
  final DateTime dueAt;
  final DateTime createdAt;
  final String? merchantId;
  final String? rideId;
  final String? orderId;

  bool get isOverdue => status == 'open' && dueAt.isBefore(DateTime.now());
}

/// Open-debt summary for one captain (migration 718). A reversal row
/// corrects a debt, so the total subtracts it. The captain reads his own
/// summary; a country admin reads any captain's (same gate as
/// get_driver_earnings_summary, 617).
class DriverObligationsSummary {
  const DriverObligationsSummary({
    required this.openTotal,
    required this.openCount,
    this.earliestDueAt,
    required this.currency,
    required this.obligations,
  });

  factory DriverObligationsSummary.fromJson(Map<String, dynamic> json) =>
      DriverObligationsSummary(
        openTotal: (json['open_total'] as num? ?? 0).toDouble(),
        openCount: (json['open_count'] as num?)?.toInt() ?? 0,
        earliestDueAt: json['earliest_due_at'] == null
            ? null
            : DateTime.parse(json['earliest_due_at'] as String),
        currency: json['currency'] as String? ?? 'EGP',
        obligations: (json['obligations'] as List? ?? [])
            .map(
              (e) => DriverObligationEntry.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
      );

  final double openTotal;
  final int openCount;
  final DateTime? earliestDueAt;
  final String currency;
  final List<DriverObligationEntry> obligations;

  static const empty = DriverObligationsSummary(
    openTotal: 0,
    openCount: 0,
    currency: 'EGP',
    obligations: [],
  );
}

/// Server-side earnings totals (migration 617). Computed over ALL rows by
/// the database — never by summing a capped, paginated client list.
class DriverEarningsSummary {
  const DriverEarningsSummary({
    required this.tripNet,
    required this.bonus,
    required this.tips,
    required this.withdrawals,
    required this.total,
    required this.count,
    required this.currency,
    this.adjustments = 0,
  });

  final double tripNet;
  final double bonus;
  final double tips;
  final double withdrawals;

  /// Correction rows (type 'adjustment', migration 617): counted in
  /// [total] and [count] alongside trips/bonus/tips; withdrawals are
  /// reported separately and never counted.
  final double adjustments;
  final double total;
  final int count;
  final String currency;

  static const empty = DriverEarningsSummary(
    tripNet: 0,
    bonus: 0,
    tips: 0,
    withdrawals: 0,
    adjustments: 0,
    total: 0,
    count: 0,
    currency: 'EGP',
  );
}
