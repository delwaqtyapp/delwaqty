import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/utils/poll_stream.dart';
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

  /// Named columns: the sensitive rides columns (pickup_otp,
  /// cash_collected_by) are not readable by clients, so no star select.
  static const _rideColumns =
      'id,rider_id,driver_id,driver_name,driver_phone,driver_photo,vehicle_type,vehicle_plate,vehicle_color,pickup_latitude,pickup_longitude,pickup_address,dropoff_latitude,dropoff_longitude,dropoff_address,ride_type,status,fare,base_fare,distance_fare,time_fare,surge_multiplier,discount_amount,promo_code,payment_method,payment_status,cash_collected_at,currency,distance,estimated_minutes,driver_latitude,driver_longitude,created_at,matched_at,arrived_at,started_at,completed_at,cancelled_at,cancellation_reason,is_shared_trip,emergency_contact_id';
  static const _pollInterval = Duration(seconds: 5);
  static const _changeKeys = [
    'status',
    'driver_id',
    'driver_latitude',
    'driver_longitude',
    'matched_at',
    'arrived_at',
    'started_at',
    'completed_at',
    'cancelled_at',
    'cash_collected_at',
  ];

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
    yield* pollingStream<Map<String, dynamic>?>(
          interval: _pollInterval,
          fetch: () => _client
              .from(_ridesTable)
              .select(_rideColumns)
              .eq('id', rideId)
              .maybeSingle(),
          changed: (a, b) {
            if (a == null || b == null) return a != b;
            return _changeKeys.any((k) => a[k] != b[k]);
          },
        )
        .map((row) {
          if (row == null) return null;
          try {
            return _rideFromRow(row);
          } catch (e) {
            debugPrint('Skipping bad ride row ${row['id']}: $e');
            return null;
          }
        })
        .where((ride) => ride != null)
        .cast<Ride>();
  }
}
