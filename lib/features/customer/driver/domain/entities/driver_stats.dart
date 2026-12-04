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

/// Dispatch readiness (migration 716): the driver-level half of the
/// dispatch_delivery (011) predicate, read live from
/// get_driver_dispatch_readiness. [eligible] means dispatch can offer this
/// captain a delivery ride; [firstBlocker] names the first failing check
/// ('offline', 'not_verified', 'no_vehicle', 'deliveries_off',
/// 'no_location') or is null when eligible. Vehicle category match and
/// radius are per-ride and are not evaluated here.
class DriverDispatchReadiness {
  const DriverDispatchReadiness({
    required this.eligible,
    required this.online,
    required this.verified,
    required this.hasActiveVehicle,
    required this.acceptsDeliveries,
    required this.hasLocation,
    this.firstBlocker,
  });

  factory DriverDispatchReadiness.fromJson(Map<String, dynamic> json) =>
      DriverDispatchReadiness(
        eligible: json['eligible'] as bool? ?? false,
        online: json['online'] as bool? ?? false,
        verified: json['verified'] as bool? ?? false,
        hasActiveVehicle: json['has_active_vehicle'] as bool? ?? false,
        acceptsDeliveries: json['accepts_deliveries'] as bool? ?? false,
        hasLocation: json['has_location'] as bool? ?? false,
        firstBlocker: json['first_blocker'] as String?,
      );

  final bool eligible;
  final bool online;
  final bool verified;
  final bool hasActiveVehicle;
  final bool acceptsDeliveries;
  final bool hasLocation;
  final String? firstBlocker;
}
