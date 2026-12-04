import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_profile.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_delivery.dart';

final supabaseDriverDataSourceProvider = Provider<SupabaseDriverDataSource>((
  ref,
) {
  return SupabaseDriverDataSource(
    ref.watch(supabaseClientProvider),
    ref.watch(loggerProvider),
  );
});

class SupabaseDriverDataSource {
  SupabaseDriverDataSource(this._client, this._logger);

  final SupabaseClient _client;
  final AppLogger _logger;

  static const String _driversTable = 'drivers';
  static const String _deliveriesTable = 'deliveries';

  /// Named columns: national_id_number and background_check_status are not
  /// readable by clients.
  static const _driverProfileColumns =
      'id,user_id,full_name,phone,vehicle_type,vehicle_plate,vehicle_color,is_online,status,is_verified,rating,total_trips,total_deliveries,current_latitude,current_longitude,created_at,earnings_balance,onboarding_completed,onboarding_step,verification_status';

  DriverProfile _profileFromRow(Map<String, dynamic> row) {
    final statusStr = row['status'] as String? ?? 'offline';
    final status = DriverStatus.values.firstWhere(
      (s) => s.name == statusStr,
      orElse: () => DriverStatus.offline,
    );
    return DriverProfile(
      id: row['id'] as String,
      userId: row['user_id'] as String,
      vehicleType: row['vehicle_type'] as String?,
      vehiclePlate: row['vehicle_plate'] as String?,
      vehicleColor: row['vehicle_color'] as String?,
      status: status,
      currentLatitude: (row['current_latitude'] as num?)?.toDouble(),
      currentLongitude: (row['current_longitude'] as num?)?.toDouble(),
      // drivers has `earnings_balance`; `total_earnings` exists only as a
      // key inside RPC JSON payloads, never as a column, so the dashboard
      // always rendered EGP 0.
      totalEarnings: (row['earnings_balance'] as num?)?.toDouble() ?? 0.0,
      totalDeliveries: row['total_deliveries'] as int? ?? 0,
      rating: (row['rating'] as num?)?.toDouble() ?? 4.5,
      createdAt: DateTime.parse(row['created_at'] as String),
      onboardingCompleted: row['onboarding_completed'] as bool? ?? false,
      onboardingStep: row['onboarding_step'] as int? ?? 0,
      verificationStatus: row['verification_status'] as String? ?? 'pending',
    );
  }

  DriverDelivery _deliveryFromRow(Map<String, dynamic> row) {
    return DriverDelivery(
      id: row['id'] as String,
      orderId: row['order_id'] as String,
      merchantName: row['merchant_name'] as String? ?? '',
      merchantAddress: row['merchant_address'] as String? ?? '',
      customerName: row['customer_name'] as String? ?? '',
      deliveryAddress: row['delivery_address'] as String? ?? '',
      customerLatitude: (row['customer_latitude'] as num?)?.toDouble(),
      customerLongitude: (row['customer_longitude'] as num?)?.toDouble(),
      status: row['status'] as String? ?? 'pending',
      deliveryFee: (row['delivery_fee'] as num?)?.toDouble(),
      notes: row['notes'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      acceptedAt: row['accepted_at'] != null
          ? DateTime.parse(row['accepted_at'] as String)
          : null,
      pickedUpAt: row['picked_up_at'] != null
          ? DateTime.parse(row['picked_up_at'] as String)
          : null,
      deliveredAt: row['delivered_at'] != null
          ? DateTime.parse(row['delivered_at'] as String)
          : null,
    );
  }

  Future<DriverProfile?> getProfile(String userId) async {
    try {
      final data = await _client
          .from(_driversTable)
          .select(_driverProfileColumns)
          .eq('user_id', userId)
          .maybeSingle();
      if (data == null) return null;
      return _profileFromRow(data);
    } catch (e, stack) {
      _logger.e('Failed to get driver profile', e, stack);
      rethrow;
    }
  }

  /// Registers the driver through the authoritative RPC.
  ///
  /// The previous implementation upserted `drivers` directly WITHOUT
  /// `full_name` (NOT NULL -> the insert always threw) and never set
  /// `is_verified` or `active_vehicle_id`, so even on success the driver
  /// could never satisfy `dispatch_delivery`'s filter. The RPC
  /// (migration 107) creates or repairs the row, verifies the driver and
  /// links an active vehicle in one transaction.
  Future<DriverProfile> registerProfile(
    String userId, {
    required String fullName,
    String? phone,
    String? vehicleType,
    String? vehiclePlate,
    String? vehicleColor,
  }) async {
    try {
      final res = await _client.rpc(
        'driver_complete_registration',
        params: {
          'p_full_name': fullName,
          'p_phone': phone,
          'p_vehicle_type': vehicleType,
          'p_vehicle_plate': vehiclePlate,
          'p_vehicle_color': vehicleColor,
        },
      );
      final driverId = (res as Map)['driver_id'] as String;
      final data = await _client
          .from(_driversTable)
          .select(_driverProfileColumns)
          .eq('id', driverId)
          .single();
      return _profileFromRow(data);
    } catch (e, stack) {
      _logger.e('Failed to register driver', e, stack);
      rethrow;
    }
  }

  Future<void> updateStatus(String profileId, DriverStatus status) async {
    try {
      await _client
          .from(_driversTable)
          .update({'status': status.name})
          .eq('id', profileId);
    } catch (e, stack) {
      _logger.e('Failed to update driver status', e, stack);
      rethrow;
    }
  }

  Future<void> updateLocation(String profileId, double lat, double lng) async {
    try {
      await _client
          .from(_driversTable)
          .update({'current_latitude': lat, 'current_longitude': lng})
          .eq('id', profileId);
    } catch (e, stack) {
      _logger.e('Failed to update location', e, stack);
      rethrow;
    }
  }

  Future<List<DriverDelivery>> getAvailableDeliveries() async {
    try {
      final data = await _client
          .from(_deliveriesTable)
          .select()
          .eq('status', 'pending')
          .order('created_at', ascending: false)
          .limit(20);
      return (data as List)
          .map((row) => _deliveryFromRow(row as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      _logger.e('Failed to get available deliveries', e, stack);
      rethrow;
    }
  }

  Future<List<DriverDelivery>> getMyDeliveries(
    String profileId, {
    String? status,
  }) async {
    try {
      var query = _client
          .from(_deliveriesTable)
          .select()
          .eq('driver_id', profileId);
      if (status != null) {
        query = query.eq('status', status);
      }
      final data = await query.order('created_at', ascending: false).limit(50);
      return (data as List)
          .map((row) => _deliveryFromRow(row as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      _logger.e('Failed to get my deliveries', e, stack);
      rethrow;
    }
  }

  // 604: the direct-table writes that used to live here (acceptDelivery,
  // rejectDelivery, updateDeliveryStatus) are DELETED, not re-routed.
  // Classification (repo AGENTS.md 12.1): production dead code — no caller
  // in lib/ or test/ — with superior replacements already in use by the
  // driver UI: accept_ride_request / reject_ride_request (offers),
  // driver_arrive / start_trip (pickup), complete_delivery /
  // complete_delivery_no_code (proof-bearing completion). The old methods
  // wrote the deliveries view directly, bypassing the ownership check, the
  // transition chain and the proof gate that migration 604 now enforces in
  // deliveries_view_update().
}
