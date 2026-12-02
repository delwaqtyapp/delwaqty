import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/utils/row_parsing.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/customer/ride/domain/entities/ride.dart';

/// Read-only stream for customer delivery tracking. The shared SQL relation
/// is still called rides; passenger ride booking is not supported.
final deliveryTripStreamProvider = StreamProvider.family<Ride, String>((
  ref,
  id,
) {
  return DeliveryTripTrackingSource(ref.watch(supabaseClientProvider))
      .watchRide(id);
});

class DeliveryTripTrackingSource {
  DeliveryTripTrackingSource(this._client);
  final SupabaseClient _client;
  static const _ridesTable = 'rides';

  /// Throws [FormatException] when the row has no usable id; the stream
  /// skips such rows instead of failing the whole tracking view (25).
  Ride _rideFromRow(Map<String, dynamic> row) {
    final id = safeId(row, 'id');
    if (id == null) throw const FormatException('ride row has no id');
    final statusStr = row['status'] as String? ?? 'searching';
    final status = RideStatus.values.firstWhere(
      (s) => s.name == statusStr,
      orElse: () => RideStatus.searching,
    );
    final typeStr = row['ride_type'] as String? ?? 'motorcycle';
    final rideType = RideType.values.firstWhere(
      (t) => t.name == typeStr,
      orElse: () => RideType.motorcycle,
    );
    return Ride(
      id: id,
      riderId: safeString(row, 'rider_id'),
      driverId: row['driver_id'] as String?,
      driverName: row['driver_name'] as String?,
      driverPhone: row['driver_phone'] as String?,
      driverPhoto: row['driver_photo'] as String?,
      vehicleType: row['vehicle_type'] as String?,
      vehiclePlate: row['vehicle_plate'] as String?,
      vehicleColor: row['vehicle_color'] as String?,
      pickupLatitude: safeDouble(row, 'pickup_latitude'),
      pickupLongitude: safeDouble(row, 'pickup_longitude'),
      pickupAddress: row['pickup_address'] as String? ?? '',
      dropoffLatitude: safeDouble(row, 'dropoff_latitude'),
      dropoffLongitude: safeDouble(row, 'dropoff_longitude'),
      dropoffAddress: row['dropoff_address'] as String? ?? '',
      rideType: rideType,
      status: status,
      fare: (row['fare'] as num?)?.toDouble(),
      baseFare: (row['base_fare'] as num?)?.toDouble(),
      distanceFare: (row['distance_fare'] as num?)?.toDouble(),
      timeFare: (row['time_fare'] as num?)?.toDouble(),
      surgeMultiplier: (row['surge_multiplier'] as num?)?.toDouble() ?? 1.0,
      discountAmount: (row['discount_amount'] as num?)?.toDouble() ?? 0.0,
      promoCode: row['promo_code'] as String?,
      paymentMethod: row['payment_method'] as String? ?? 'cash',
      paymentStatus: row['payment_status'] as String? ?? 'pending',
      cashCollectedAt: safeDateTime(row, 'cash_collected_at'),
      currency: row['currency'] as String? ?? 'EGP',
      distance: (row['distance'] as num?)?.toDouble(),
      estimatedMinutes: (row['estimated_minutes'] as num?)?.toInt(),
      driverLatitude: (row['driver_latitude'] as num?)?.toDouble(),
      driverLongitude: (row['driver_longitude'] as num?)?.toDouble(),
      createdAt:
          safeDateTime(row, 'created_at') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      matchedAt: safeDateTime(row, 'matched_at'),
      arrivedAt: safeDateTime(row, 'arrived_at'),
      startedAt: safeDateTime(row, 'started_at'),
      completedAt: safeDateTime(row, 'completed_at'),
      cancelledAt: safeDateTime(row, 'cancelled_at'),
      cancellationReason: row['cancellation_reason'] as String?,
      isSharedTrip: row['is_shared_trip'] as bool? ?? false,
      emergencyContactId: row['emergency_contact_id'] as String?,
    );
  }

  /// A missing/hidden ride used to produce an empty stream forever, so the
  /// tracking page stayed on the shimmer (Area A finding 24). Now a
  /// one-shot fetch runs first: no row → [StateError] `ride_not_found`,
  /// which the page renders as an error state with retry.
  Stream<Ride> watchRide(String rideId) async* {
    final first = await _client
        .from(_ridesTable)
        .select('id')
        .eq('id', rideId)
        .maybeSingle();
    if (first == null) throw StateError('ride_not_found');
    yield* _client
        .from(_ridesTable)
        .stream(primaryKey: ['id'])
        .eq('id', rideId)
        .map((rows) {
          if (rows.isEmpty) return null;
          try {
            return _rideFromRow(rows.first);
          } catch (e) {
            debugPrint('Skipping bad ride row ${rows.first['id']}: $e');
            return null;
          }
        })
        .where((ride) => ride != null)
        .cast<Ride>();
  }
}
