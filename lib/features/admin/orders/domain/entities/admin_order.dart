/// Read models for the admin orders screens (workstream E / migration 813).
///
/// The shapes mirror the jsonb the RPCs return: `admin_order_list` rows,
/// `admin_order_detail` (order + ride + offers + audit) and
/// `admin_order_delivery_offers`. Numeric columns arrive from PostgREST as
/// either num or String depending on the driver, so every amount goes through
/// [_asDouble].
class AdminOrderSummary {
  const AdminOrderSummary({
    required this.id,
    required this.status,
    required this.createdAt,
    this.dispatchStatus,
    this.paymentStatus,
    this.totalAmount,
    this.merchantId,
    this.merchantName,
    this.customerId,
    this.driverId,
    this.deliveryAddress,
    this.rideId,
    this.rideStatus,
    this.deliveryStatus,
  });

  final String id;
  final String status;
  final DateTime? createdAt;
  final String? dispatchStatus;
  final String? paymentStatus;
  final double? totalAmount;
  final String? merchantId;
  final String? merchantName;
  final String? customerId;
  final String? driverId;
  final String? deliveryAddress;
  final String? rideId;
  final String? rideStatus;
  final String? deliveryStatus;

  bool get hasDelivery => rideId != null;

  factory AdminOrderSummary.fromJson(Map<String, dynamic> json) {
    return AdminOrderSummary(
      id: json['id'] as String,
      status: (json['status'] as String?) ?? 'unknown',
      createdAt: _asDate(json['created_at']),
      dispatchStatus: json['dispatch_status'] as String?,
      paymentStatus: json['payment_status'] as String?,
      totalAmount: _asDouble(json['total_amount']),
      merchantId: json['merchant_id'] as String?,
      merchantName: json['merchant_name'] as String?,
      customerId: json['customer_id'] as String?,
      driverId: json['driver_id'] as String?,
      deliveryAddress: json['delivery_address'] as String?,
      rideId: json['ride_id'] as String?,
      rideStatus: json['ride_status'] as String?,
      deliveryStatus: json['delivery_status'] as String?,
    );
  }
}

/// One page of `admin_order_list`, with the total the caller can see.
class AdminOrderPage {
  const AdminOrderPage({
    required this.total,
    required this.offset,
    required this.limit,
    required this.rows,
  });

  final int total;
  final int offset;
  final int limit;
  final List<AdminOrderSummary> rows;

  bool get hasMore => offset + rows.length < total;

  factory AdminOrderPage.fromJson(Map<String, dynamic> json) {
    final rows = (json['rows'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(AdminOrderSummary.fromJson)
        .toList(growable: false);
    return AdminOrderPage(
      total: (json['total'] as num?)?.toInt() ?? rows.length,
      offset: (json['offset'] as num?)?.toInt() ?? 0,
      limit: (json['limit'] as num?)?.toInt() ?? rows.length,
      rows: rows,
    );
  }
}

/// The offer a captain received for this delivery.
class AdminDeliveryOffer {
  const AdminDeliveryOffer({
    required this.offerId,
    required this.driverId,
    required this.status,
    this.captainName,
    this.offeredAt,
    this.respondedAt,
    this.expiresAt,
    this.etaMinutes,
  });

  final String offerId;
  final String driverId;
  final String status;
  final String? captainName;
  final DateTime? offeredAt;
  final DateTime? respondedAt;
  final DateTime? expiresAt;
  final int? etaMinutes;

  factory AdminDeliveryOffer.fromJson(Map<String, dynamic> json) {
    return AdminDeliveryOffer(
      offerId: json['offer_id'] as String,
      driverId: json['driver_id'] as String,
      status: (json['status'] as String?) ?? 'unknown',
      captainName: json['captain_name'] as String?,
      offeredAt: _asDate(json['offered_at']),
      respondedAt: _asDate(json['responded_at']),
      expiresAt: _asDate(json['expires_at']),
      etaMinutes: (json['eta_minutes'] as num?)?.toInt(),
    );
  }
}

/// The audit trail the detail screen shows for one order.
class AdminOrderAuditEntry {
  const AdminOrderAuditEntry({
    required this.action,
    required this.createdAt,
    this.actor,
    this.reason,
    this.after,
  });

  final String action;
  final DateTime? createdAt;
  final String? actor;
  final String? reason;
  final Map<String, dynamic>? after;

  factory AdminOrderAuditEntry.fromJson(Map<String, dynamic> json) {
    return AdminOrderAuditEntry(
      action: (json['action'] as String?) ?? 'unknown',
      createdAt: _asDate(json['created_at']),
      actor: json['actor'] as String?,
      reason: json['reason'] as String?,
      after: json['after'] as Map<String, dynamic>?,
    );
  }
}

/// `admin_order_detail`: the order row, its linked ride, its offers and the
/// last audit rows. The order and ride stay as raw maps on purpose: the screens
/// show a handful of fields and the admin must see whatever the row carries,
/// including columns added later.
class AdminOrderDetail {
  const AdminOrderDetail({
    required this.order,
    required this.offers,
    required this.audit,
    this.ride,
  });

  final Map<String, dynamic> order;
  final Map<String, dynamic>? ride;
  final List<AdminDeliveryOffer> offers;
  final List<AdminOrderAuditEntry> audit;

  String get id => order['id'] as String;
  String get status => (order['status'] as String?) ?? 'unknown';
  String? get rideId => ride?['id'] as String?;
  String? get rideStatus => ride?['status'] as String?;
  String? get rideDriverName => ride?['driver_name'] as String?;

  factory AdminOrderDetail.fromJson(Map<String, dynamic> json) {
    final offers = (json['offers'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(AdminDeliveryOffer.fromJson)
        .toList(growable: false);
    final audit = (json['audit'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(AdminOrderAuditEntry.fromJson)
        .toList(growable: false);
    return AdminOrderDetail(
      order:
          (json['order'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
      ride: json['ride'] as Map<String, dynamic>?,
      offers: offers,
      audit: audit,
    );
  }
}

double? _asDouble(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

DateTime? _asDate(Object? value) {
  if (value is String) return DateTime.tryParse(value);
  return null;
}
