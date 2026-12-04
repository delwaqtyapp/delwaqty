/// A problem report the captain filed about a delivery (681). The captain
/// reads his own reports back through get_my_delivery_incidents; resolving
/// stays admin-only, and the resolution shows here when support closes it.
class DriverIncident {
  const DriverIncident({
    required this.id,
    required this.rideId,
    this.orderId,
    required this.kind,
    this.note,
    required this.status,
    this.resolution,
    required this.createdAt,
    this.resolvedAt,
  });

  factory DriverIncident.fromJson(Map<String, dynamic> row) => DriverIncident(
    id: row['id'] as String? ?? '',
    rideId: row['ride_id'] as String? ?? '',
    orderId: row['order_id'] as String?,
    kind: row['kind'] as String? ?? '',
    note: (row['note'] as String?)?.trim(),
    status: row['status'] as String? ?? 'open',
    resolution: (row['resolution'] as String?)?.trim(),
    createdAt:
        DateTime.tryParse(row['created_at'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    resolvedAt: row['resolved_at'] == null
        ? null
        : DateTime.tryParse(row['resolved_at'] as String),
  );

  final String id;
  final String rideId;
  final String? orderId;
  final String kind;
  final String? note;
  final String status;
  final String? resolution;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  bool get isResolved => status == 'resolved';
}
