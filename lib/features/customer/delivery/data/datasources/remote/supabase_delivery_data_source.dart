import 'dart:async';
import 'dart:convert';

import 'package:delwaqty/core/errors/commission_rate_reporting.dart';
import 'package:delwaqty/core/utils/rpc_result.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/utils/poll_stream.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/merchant_profile.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/driver_capability.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_pricing.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/driver_stats.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/ride_offer.dart';
import 'package:delwaqty/features/customer/ride/domain/entities/ride.dart';

final supabaseDeliveryDataSourceProvider = Provider<SupabaseDeliveryDataSource>(
  (ref) {
    return SupabaseDeliveryDataSource(ref.watch(supabaseClientProvider));
  },
);

class SupabaseDeliveryDataSource {
  SupabaseDeliveryDataSource(this._client);

  /// Delivery service types the platform currently serves: every type in
  /// the rides.service_type check constraint (000_baseline) except 'ride'
  /// and one retired type the DB cleanup migration drops from the
  /// constraint. Anything else, including unknown types, must never
  /// surface as an offerable or active delivery on the driver app.
  /// The route screen is a handful of stops, not a fleet view; the cap keeps
  /// a bad query from turning into a hundred map markers on a slow phone.
  static const int _maxRouteStops = 20;

  /// Route screen refresh cadence. The hub polls every 5s because an offer is
  /// time-critical; a carried run changes far less often, and ten seconds
  /// costs an old phone less battery.
  static const Duration _routeRefreshInterval = Duration(seconds: 10);

  static const Set<String> supportedDeliveryServiceTypes = {
    'food_delivery',
    'grocery_delivery',
    'marketplace_delivery',
    'courier',
    'package_delivery',
    'document_delivery',
    'flower_delivery',
    'retail_delivery',
  };

  static bool isSupportedDeliveryServiceType(String? serviceType) =>
      supportedDeliveryServiceTypes.contains(serviceType);

  final SupabaseClient _client;

  /// Columns a client may read from rides. pickup_otp is deliberately
  /// absent: the code is generated server-side at accept (217), never
  /// returned to the driver (accept_ride_request withholds it), and never
  /// verified server-side, so no client payload may carry it (604).
  /// merchant_name / merchant_address are read by _deliveryFromRow as
  /// nullable and are never columns of rides, so they stay out of the list
  /// (selecting them would error); they arrive as null, as before.
  static const _deliveryRowColumns =
      'id,service_type,merchant_id,rider_id,driver_id,driver_name,'
      'driver_phone,pickup_latitude,pickup_longitude,pickup_address,'
      'pickup_notes,dropoff_latitude,dropoff_longitude,dropoff_address,'
      'dropoff_notes,priority,status,fare,delivery_fee,currency,distance,'
      'estimated_minutes,items_summary,weight_kg,signature_required,'
      'otp_required,delivery_proof_url,scheduled_at,created_at,matched_at,'
      'arrived_at,started_at,completed_at,cancelled_at,cancellation_reason,'
      'recipient_name,recipient_phone,order_id';

  /// Columns the offer fallback may read: the fields _offerFromRow needs,
  /// plus the status / service_type guards. Same pickup_otp exclusion (604).
  static const _offerRowColumns =
      'id,ride_type,service_type,status,pickup_latitude,pickup_longitude,'
      'pickup_address,dropoff_latitude,dropoff_longitude,dropoff_address,'
      'fare,currency,distance';

  Map<String, dynamic> _checkRpc(dynamic data) =>
      checkedRpcResult(data, onFailure: DeliveryException.new);

  DeliveryOrder _deliveryFromRow(Map<String, dynamic> row) {
    return DeliveryOrder(
      id: row['id'] as String,
      serviceType: row['service_type'] as String? ?? 'ride',
      merchantId: row['merchant_id'] as String?,
      merchantName: row['merchant_name'] as String?,
      merchantAddress: row['merchant_address'] as String?,
      riderId: row['rider_id'] as String?,
      driverId: row['driver_id'] as String?,
      driverName: row['driver_name'] as String?,
      driverPhone: row['driver_phone'] as String?,
      pickupLatitude: (row['pickup_latitude'] as num).toDouble(),
      pickupLongitude: (row['pickup_longitude'] as num).toDouble(),
      pickupAddress: row['pickup_address'] as String? ?? '',
      pickupNotes: row['pickup_notes'] as String?,
      dropoffLatitude: (row['dropoff_latitude'] as num).toDouble(),
      dropoffLongitude: (row['dropoff_longitude'] as num).toDouble(),
      dropoffAddress: row['dropoff_address'] as String? ?? '',
      dropoffNotes: row['dropoff_notes'] as String?,
      priority: row['priority'] as String? ?? 'standard',
      status: row['status'] as String? ?? 'searching',
      fare: (row['fare'] as num?)?.toDouble(),
      deliveryFee: (row['delivery_fee'] as num?)?.toDouble(),
      currency: row['currency'] as String? ?? 'EGP',
      distance: (row['distance'] as num?)?.toDouble(),
      estimatedMinutes: (row['estimated_minutes'] as num?)?.toInt(),
      itemsSummary: row['items_summary'] as String?,
      weightKg: (row['weight_kg'] as num?)?.toDouble(),
      signatureRequired: row['signature_required'] as bool? ?? false,
      otpRequired: row['otp_required'] as bool? ?? true,
      deliveryProofUrl: row['delivery_proof_url'] as String?,
      scheduledAt: row['scheduled_at'] != null
          ? DateTime.parse(row['scheduled_at'] as String)
          : null,
      createdAt: row['created_at'] != null
          ? DateTime.parse(row['created_at'] as String)
          : null,
      matchedAt: row['matched_at'] != null
          ? DateTime.parse(row['matched_at'] as String)
          : null,
      arrivedAt: row['arrived_at'] != null
          ? DateTime.parse(row['arrived_at'] as String)
          : null,
      startedAt: row['started_at'] != null
          ? DateTime.parse(row['started_at'] as String)
          : null,
      completedAt: row['completed_at'] != null
          ? DateTime.parse(row['completed_at'] as String)
          : null,
      cancelledAt: row['cancelled_at'] != null
          ? DateTime.parse(row['cancelled_at'] as String)
          : null,
      cancellationReason: row['cancellation_reason'] as String?,
      recipientName: row['recipient_name'] as String?,
      recipientPhone: row['recipient_phone'] as String?,
    );
  }

  RideOffer _offerFromRow(Map<String, dynamic> req, Map<String, dynamic> ride) {
    final rideType = RideType.values.firstWhere(
      (t) => t.name == (ride['ride_type'] as String?),
      orElse: () => RideType.motorcycle,
    );
    return RideOffer(
      requestId: req['id'] as String,
      rideId: req['ride_id'] as String,
      driverId: req['driver_id'] as String,
      rideType: rideType,
      pickupLatitude: (ride['pickup_latitude'] as num).toDouble(),
      pickupLongitude: (ride['pickup_longitude'] as num).toDouble(),
      pickupAddress: ride['pickup_address'] as String? ?? '',
      dropoffLatitude: (ride['dropoff_latitude'] as num).toDouble(),
      dropoffLongitude: (ride['dropoff_longitude'] as num).toDouble(),
      dropoffAddress: ride['dropoff_address'] as String? ?? '',
      fare: (ride['fare'] as num?)?.toDouble() ?? 0.0,
      currency: ride['currency'] as String? ?? 'EGP',
      distanceKm: (ride['distance'] as num?)?.toDouble() ?? 0.0,
      pickupDistanceKm: (req['distance_km'] as num?)?.toDouble() ?? 0.0,
      etaMinutes: (req['eta_minutes'] as num?)?.toInt() ?? 0,
      offeredAt: DateTime.parse(req['offered_at'] as String),
      expiresAt: DateTime.parse(req['expires_at'] as String),
    );
  }

  // ── Customer courier request ──

  // ── Dispatch ──

  Future<String> dispatchDelivery(
    String rideId, {
    double radiusKm = 10,
    int limit = 5,
  }) async {
    final map = _checkRpc(
      await _client.rpc(
        'dispatch_delivery',
        params: {
          'p_ride_id': rideId,
          'p_radius_km': radiusKm,
          'p_limit': limit,
        },
      ),
    );
    return map['offered_to']?.toString() ?? '0';
  }

  Future<String> acceptDeliveryRequest(String rideId, String driverId) async {
    final map = _checkRpc(
      await _client.rpc(
        'accept_ride_request',
        params: {'p_ride_id': rideId, 'p_driver_id': driverId},
      ),
    );
    return map['otp'] as String? ?? '';
  }

  Future<void> rejectDeliveryRequest(String rideId, String driverId) async {
    _checkRpc(
      await _client.rpc(
        'reject_ride_request',
        params: {'p_ride_id': rideId, 'p_driver_id': driverId},
      ),
    );
  }

  Stream<List<RideOffer>> watchDeliveryOffers(String driverId) {
    return _client
        .from('ride_requests')
        .stream(primaryKey: ['id'])
        .eq('driver_id', driverId)
        .asyncMap((rows) async {
          final offered = rows.where((r) => r['status'] == 'offered').toList();
          if (offered.isEmpty) return <RideOffer>[];
          final offers = <RideOffer>[];
          for (final req in offered) {
            final expiresAt = DateTime.parse(req['expires_at'] as String);
            if (expiresAt.isBefore(DateTime.now())) continue;
            // 581: the rides base row is closed to a driver who was only
            // offered the ride. This RPC returns the offer-safe fields only
            // (area-level dropoff, rounded coordinates, no recipient data).
            final rideRow = await _fetchOfferRide(req['ride_id'] as String);
            if (rideRow == null) continue;
            if (rideRow['status'] != 'searching') continue;
            if (!isSupportedDeliveryServiceType(
              rideRow['service_type'] as String?,
            )) {
              continue;
            }
            offers.add(_offerFromRow(req, rideRow));
          }
          return offers;
        });
  }

  Future<Map<String, dynamic>?> _fetchOfferRide(String rideId) async {
    try {
      final res = await _client.rpc(
        'get_delivery_offer_ride',
        params: {'p_ride_id': rideId},
      );
      final rows = res is List ? res : (res == null ? const [] : [res]);
      if (rows.isEmpty) return null;
      return Map<String, dynamic>.from(rows.first as Map);
    } on PostgrestException catch (e) {
      // Rollout safety: before migration 581 is applied the RPC does not exist
      // (PGRST202 / 42883). Fall back to the pre-581 base-row read so offers
      // keep showing. After 581 the RPC exists and this branch never runs.
      if (e.code != 'PGRST202' && e.code != '42883') rethrow;
      final row = await _client
          .from('rides')
          .select(_offerRowColumns)
          .eq('id', rideId)
          .maybeSingle();
      return row == null ? null : Map<String, dynamic>.from(row);
    }
  }

  // ── Lifecycle ──

  // 604: the realtime stream returned the full rides row — including
  // pickup_otp — to the assigned driver, and a Supabase stream cannot
  // restrict columns. So this polls the same explicit-column query as
  // getActiveDelivery: an immediate first read, then every 5 seconds,
  // yielding only when the delivery actually changed. Status changes
  // surface within one poll interval instead of instantly; transient read
  // failures keep the last known value instead of closing the stream.
  Stream<DeliveryOrder?> watchActiveDelivery(String driverId) async* {
    DeliveryOrder? last;
    while (true) {
      try {
        final current = await getActiveDelivery(driverId);
        if (current != last) {
          last = current;
          yield current;
        }
      } catch (_) {
        // Transient read failure: keep the last known value, retry next tick.
      }
      await Future.delayed(const Duration(seconds: 5));
    }
  }

  Future<DeliveryOrder?> getActiveDelivery(String driverId) async {
    final row = await _client
        .from('rides')
        .select(_deliveryRowColumns)
        .eq('driver_id', driverId)
        .inFilter('service_type', supportedDeliveryServiceTypes.toList())
        .inFilter('status', ['matched', 'arrived', 'inTrip'])
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    if (row == null) return null;
    return _enrichWithOrderContact(row, _deliveryFromRow(row));
  }

  /// Every delivery the captain is carrying right now, oldest first.
  ///
  /// [getActiveDelivery] answers the hub's one-at-a-time question; this
  /// answers the route screen's multi-stop one. Same explicit-column read and
  /// same status set, so a stop can never appear on the route that the detail
  /// page would refuse to open.
  Future<List<DeliveryOrder>> getActiveDeliveries(String driverId) async {
    final rows = await _client
        .from('rides')
        .select(_deliveryRowColumns)
        .eq('driver_id', driverId)
        .inFilter('service_type', supportedDeliveryServiceTypes.toList())
        .inFilter('status', ['matched', 'arrived', 'inTrip'])
        .order('created_at', ascending: true)
        .limit(_maxRouteStops);
    if (rows.isEmpty) return const <DeliveryOrder>[];
    final contacts = await _orderContacts();
    final orders = <DeliveryOrder>[];
    for (final row in rows) {
      final map = row as Map<String, dynamic>;
      final orderId = map['order_id'] as String?;
      orders.add(
        mergeContact(
          _deliveryFromRow(map),
          contacts[orderId],
          orderRow: orderId != null,
        ),
      );
    }
    return orders;
  }

  /// The captain's order contacts in one call, keyed by order id.
  ///
  /// One RPC for the whole run instead of one per stop: on a slow phone a
  /// round trip per stop would hold the route screen on a spinner.
  Future<Map<String, Map<String, dynamic>>> _orderContacts() async {
    try {
      final rows = await _client.rpc('driver_order_contacts');
      return <String, Map<String, dynamic>>{
        for (final row in (rows as List<dynamic>))
          if (row is Map<String, dynamic> && row['order_id'] is String)
            row['order_id'] as String: row,
      };
    } catch (_) {
      // Contact enrichment is best-effort; the stops already loaded.
      return const <String, Map<String, dynamic>>{};
    }
  }

  /// Merges the scoped contact RPC answer into a stop.
  ///
  /// 663: for an order the RPC is the ONLY source of the customer's contact,
  /// so its answer is authoritative in both directions. When the customer
  /// withdraws consent the RPC stops returning the row, and `?? order.phone`
  /// would keep showing the number it showed before. So an order row takes
  /// whatever the RPC says, including nothing. Ride rows carry their own
  /// recipient_* from the deliveries view, and there the RPC can only add.
  @visibleForTesting
  static DeliveryOrder mergeContact(
    DeliveryOrder order,
    Map<String, dynamic>? contact, {
    required bool orderRow,
  }) {
    final phone = contact?['phone'] as String?;
    final name = contact?['full_name'] as String?;
    if (!orderRow) {
      if (contact == null) return order;
      return order.copyWith(
        recipientPhone: phone ?? order.recipientPhone,
        recipientName: name ?? order.recipientName,
      );
    }
    return order.copyWith(
      recipientPhone: _nonBlank(phone),
      recipientName: _nonBlank(name),
    );
  }

  static String? _nonBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Polls the captain's carried deliveries for the route screen: an
  /// immediate first read, then every ten seconds, yielding only when the set
  /// or a status changed. A completed stop therefore drops out of the run
  /// within one interval without a manual refresh.
  Stream<List<DeliveryOrder>> watchActiveDeliveries(String driverId) =>
      watchRun(
        () => getActiveDeliveries(driverId),
        interval: _routeRefreshInterval,
      );

  /// The polling loop behind [watchActiveDeliveries], with the read and the
  /// interval passed in so both review findings stay testable.
  ///
  /// A controller rather than an async* loop: an async* generator only
  /// notices a cancelled subscription at a yield, so a run that stopped
  /// changing kept the old loop alive. Here the timer stops with the screen.
  @visibleForTesting
  static Stream<List<DeliveryOrder>> watchRun(
    Future<List<DeliveryOrder>> Function() read, {
    Duration interval = const Duration(seconds: 10),
  }) {
    late final StreamController<List<DeliveryOrder>> controller;
    Timer? timer;
    var reading = false;
    // 663: null, not '', so the FIRST read always emits. An empty run has the
    // empty signature, and starting the sentinel at '' made the first empty
    // answer indistinguishable from "nothing read yet": the screen waited on
    // a stream that would never speak until an order appeared.
    String? lastSignature;

    Future<void> tick() async {
      if (reading || controller.isClosed) return;
      reading = true;
      try {
        final current = await read();
        final signature = current
            .map((order) => '${order.id}:${order.status}')
            .join(',');
        if (signature != lastSignature) {
          lastSignature = signature;
          if (!controller.isClosed) controller.add(current);
        }
      } catch (error, stack) {
        // 663: do not swallow. A silent catch left the screen frozen looking
        // healthy; the failure is forwarded so the driver is told the run is
        // out of date, and the next tick tries again.
        if (!controller.isClosed) controller.addError(error, stack);
      } finally {
        reading = false;
      }
    }

    controller = StreamController<List<DeliveryOrder>>(
      onListen: () {
        unawaited(tick());
        timer = Timer.periodic(interval, (_) => unawaited(tick()));
      },
      onCancel: () {
        timer?.cancel();
        timer = null;
      },
    );
    return controller.stream;
  }

  /// Food orders carry no recipient_* on the ride; the customer's contact
  /// lives on the ordering user, reachable for a driver only through the
  /// scoped driver_order_contacts RPC (migration 224, item 18).
  Future<DeliveryOrder> _enrichWithOrderContact(
    Map<String, dynamic> row,
    DeliveryOrder order,
  ) async {
    final hasPhone = order.recipientPhone?.trim().isNotEmpty == true;
    final orderId = row['order_id'] as String?;
    if (hasPhone || orderId == null) return order;
    try {
      final rows = await _client.rpc('driver_order_contacts');
      for (final c in (rows as List<dynamic>)) {
        final contact = c as Map<String, dynamic>;
        if (contact['order_id'] == orderId) {
          return mergeContact(order, contact, orderRow: true);
        }
      }
      // 663: the RPC answered and has no row for this order, so there is no
      // consent to show a contact. Clear anything cached rather than leave a
      // withdrawn number on the delivery page.
      return mergeContact(order, null, orderRow: true);
    } catch (_) {
      // Contact enrichment is best-effort; the order itself already loaded.
    }
    return order;
  }

  Future<DeliveryOrder?> getDeliveryOrderById(String id) async {
    final row = await _client
        .from('rides')
        .select(_deliveryRowColumns)
        .eq('id', id)
        .maybeSingle();
    if (row == null) return null;
    return _enrichWithOrderContact(row, _deliveryFromRow(row));
  }

  Future<void> driverArrivedAtPickup(String rideId, String driverId) async {
    _checkRpc(
      await _client.rpc(
        'driver_arrive',
        params: {'p_ride_id': rideId, 'p_driver_id': driverId},
      ),
    );
  }

  Future<void> startDelivery(String rideId, String driverId, String otp) async {
    _checkRpc(
      await _client.rpc(
        'start_trip',
        params: {'p_ride_id': rideId, 'p_driver_id': driverId, 'p_otp': otp},
      ),
    );
  }

  Future<double> completeDelivery(
    String rideId,
    String driverId, {
    String? proofUrl,
    String? recipientOtp,
    double? finalDistanceKm,
  }) async {
    final dynamic res;
    try {
      res = await _client.rpc(
        'complete_delivery',
        params: {
          'p_ride_id': rideId,
          'p_driver_id': driverId,
          'p_proof_url': proofUrl,
          'p_recipient_otp': recipientOtp,
          'p_final_distance': finalDistanceKm,
        },
      );
    } catch (e) {
      // The raise rolls the delivery back; report it out-of-band
      // (migration 617) without delaying the error.
      if (isCommissionRateMissingError(e)) {
        unawaited(
          reportCommissionRateMissing(
            client: _client,
            kind: 'driver',
            referenceType: 'ride',
            referenceId: rideId,
          ),
        );
      }
      rethrow;
    }
    final map = _checkRpc(res);
    return (map['fare'] as num?)?.toDouble() ?? 0.0;
  }

  Future<void> cancelDelivery(
    String rideId, {
    String? reason,
    bool byDriver = false,
  }) async {
    _checkRpc(
      await _client.rpc(
        'cancel_ride_lifecycle',
        params: {
          'p_ride_id': rideId,
          // The actor must be explicit: hard-coding 'driver' mis-attributed
          // (or outright rejected) the customer's own cancel action.
          'p_by': byDriver ? 'driver' : 'rider',
          'p_reason': reason,
        },
      ),
    );
  }

  /// Files a custody incident for a delivery whose goods are already with
  /// the driver. The server refuses plain cancellation at that stage.
  Future<void> reportIncident(
    String rideId,
    String kind, {
    String? note,
  }) async {
    _checkRpc(
      await _client.rpc(
        'report_delivery_incident',
        params: {'p_ride_id': rideId, 'p_kind': kind, 'p_note': note},
      ),
    );
  }

  // ── Pricing ──

  Future<DeliveryPricingModel> getDeliveryPricing(String serviceType) async {
    final row = await _client
        .from('delivery_pricing')
        .select()
        .eq('service_type', serviceType)
        .eq('is_active', true)
        .maybeSingle();
    if (row == null) throw DeliveryException('pricing_not_found');
    return DeliveryPricingModel(
      serviceType: row['service_type'] as String,
      baseFee: (row['base_fee'] as num).toDouble(),
      perKm: (row['per_km'] as num).toDouble(),
      perKg: (row['per_kg'] as num?)?.toDouble() ?? 0,
      minimumFee: (row['minimum_fee'] as num).toDouble(),
      priorityMultiplier:
          (row['priority_multiplier'] as num?)?.toDouble() ?? 1.0,
      expressMultiplier: (row['express_multiplier'] as num?)?.toDouble() ?? 1.5,
      currency: row['currency'] as String? ?? 'EGP',
    );
  }

  Future<Map<String, dynamic>> estimateDeliveryFee(
    String serviceType,
    double distanceKm, {
    double weightKg = 1.0,
    String priority = 'standard',
  }) async {
    final map = _checkRpc(
      await _client.rpc(
        'estimate_delivery_fee',
        params: {
          'p_service_type': serviceType,
          'p_distance_km': distanceKm,
          'p_weight_kg': weightKg,
          'p_priority': priority,
        },
      ),
    );
    return Map<String, dynamic>.from(map);
  }

  // ── Driver capabilities ──

  Future<DriverCapability> getDriverCapabilities(String driverId) async {
    // 198: the drivers table no longer exposes raw rows to non-parties;
    // capability/discovery reads go through the safe-column directory view.
    final row = await _client
        .from('driver_directory')
        .select(
          'service_types, accepts_deliveries, max_delivery_distance_km, max_weight_kg',
        )
        .eq('id', driverId)
        .maybeSingle();
    if (row == null) throw DeliveryException('driver_not_found');
    return DriverCapability(
      driverId: driverId,
      serviceTypes: (row['service_types'] as List?)?.cast<String>() ?? ['ride'],
      acceptsDeliveries: row['accepts_deliveries'] as bool? ?? false,
      maxDeliveryDistanceKm:
          (row['max_delivery_distance_km'] as num?)?.toDouble() ?? 15,
      maxWeightKg: (row['max_weight_kg'] as num?)?.toDouble() ?? 20,
    );
  }

  Future<void> updateDriverCapabilities(
    String driverId, {
    required List<String> serviceTypes,
    bool acceptsDeliveries = true,
    double maxDistance = 15,
    double maxWeight = 20,
  }) async {
    _checkRpc(
      await _client.rpc(
        'update_driver_capabilities',
        params: {
          'p_driver_id': driverId,
          'p_service_types': serviceTypes,
          'p_accepts_deliveries': acceptsDeliveries,
          'p_max_delivery_distance': maxDistance,
          'p_max_weight': maxWeight,
        },
      ),
    );
  }

  // ── Merchant profiles ──

  Future<MerchantProfile?> getMerchantProfile(String merchantId) async {
    final row = await _client
        .from('merchant_profiles')
        .select()
        .eq('merchant_id', merchantId)
        .maybeSingle();
    if (row == null) return null;
    return MerchantProfile(
      id: row['id'] as String,
      merchantId: row['merchant_id'] as String,
      userId: row['user_id'] as String,
      serviceTypes:
          (row['service_types'] as List?)?.cast<String>() ?? ['food_delivery'],
      acceptsDirectDispatch: row['accepts_direct_dispatch'] as bool? ?? true,
      averagePrepTimeMinutes: row['average_prep_time_minutes'] as int? ?? 15,
      maxDeliveryRadiusKm:
          (row['max_delivery_radius_km'] as num?)?.toDouble() ?? 5.0,
      autoAcceptOrders: row['auto_accept_orders'] as bool? ?? false,
      isActive: row['is_active'] as bool? ?? true,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  Future<void> upsertMerchantProfile({
    required String merchantId,
    required String userId,
    List<String>? serviceTypes,
    int? averagePrepTime,
    double? maxRadius,
  }) async {
    await _client.from('merchant_profiles').upsert({
      'merchant_id': merchantId,
      'user_id': userId,
      'service_types': ?serviceTypes,
      'average_prep_time_minutes': ?averagePrepTime,
      'max_delivery_radius_km': ?maxRadius,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  // ── Stats (reuse existing dispatch) ──

  Future<DriverStats> getDashboardStats(String driverId) async {
    final map = _checkRpc(
      await _client.rpc(
        'driver_dashboard_stats',
        params: {'p_driver_id': driverId},
      ),
    );
    return DriverStats(
      todayRides: (map['today_rides'] as num?)?.toInt() ?? 0,
      todayEarnings: (map['today_earnings'] as num?)?.toDouble() ?? 0,
      weekEarnings: (map['week_earnings'] as num?)?.toDouble() ?? 0,
      balance: (map['balance'] as num?)?.toDouble() ?? 0,
      pendingWithdrawals: (map['pending_withdrawals'] as num?)?.toDouble() ?? 0,
      totalTrips: (map['total_trips'] as num?)?.toInt() ?? 0,
      rating: (map['rating'] as num?)?.toDouble() ?? 0,
      acceptanceRate: (map['acceptance_rate'] as num?)?.toDouble() ?? 100,
      currency: 'EGP',
    );
  }

  Future<List<DriverEarning>> getEarnings(
    String driverId, {
    int limit = 30,
  }) async {
    final rows = await _client
        .from('driver_earnings')
        .select()
        .eq('driver_id', driverId)
        .order('created_at', ascending: false)
        .limit(limit);
    return (rows as List).map((r) {
      final row = Map<String, dynamic>.from(r as Map);
      return DriverEarning(
        id: row['id'] as String,
        type: row['type'] as String? ?? 'trip',
        amount: (row['amount'] as num).toDouble(),
        currency: row['currency'] as String? ?? 'EGP',
        rideId: row['ride_id'] as String?,
        description: row['description'] as String?,
        createdAt: DateTime.parse(row['created_at'] as String),
      );
    }).toList();
  }

  // ── Rating ──

  Future<void> rateDelivery(
    String rideId,
    String driverId,
    int stars, {
    String? comment,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) {
      throw DeliveryException('unauthenticated');
    }
    await _client.from('ride_ratings').upsert({
      'ride_id': rideId,
      'rater_id': uid,
      'ratee_role': 'driver',
      'stars': stars,
      'comment': ?comment,
    }, onConflict: 'ride_id,rater_id');
  }

  // ── Cash handoff (migration 392) ──

  /// What the assigned captain should collect on this delivery. Returns null
  /// when the server hides the ride (not the assigned driver) — the caller
  /// simply does not render the cash card.
  Future<CashCollectionState?> getCashCollectionState(String rideId) async {
    final data = await _client.rpc(
      'driver_cash_collection_state',
      params: {'p_ride_id': rideId},
    );
    final map = Map<String, dynamic>.from(data as Map);
    if (map['ok'] != true) return null;
    return CashCollectionState.fromJson(map);
  }

  /// The captain's "تم التحصيل" tap. The server stamps the ride and the
  /// linked commerce order atomically; a replay answers ALREADY_COLLECTED.
  Future<CashCollectionResult> confirmCashCollection(String rideId) async {
    final data = await _client.rpc(
      'confirm_cash_collection',
      params: {'p_reference_type': 'ride', 'p_reference_id': rideId},
    );
    final map = Map<String, dynamic>.from(data as Map);
    final result = CashCollectionResult.fromJson(map);
    if (!result.ok) {
      throw DeliveryException(result.code);
    }
    return result;
  }

  /// The delivery ride linked to a commerce order (latest non-cancelled),
  /// for the customer's post-collection driver rating.
  /// Realtime stream of the delivery ride linked to a commerce order. The
  /// customer's rating card listens to this, so it unlocks as soon as the
  /// captain's "تم التحصيل" stamp lands — no manual refresh (review #71).
  Stream<OrderDeliveryRide?> watchOrderDeliveryRide(String orderId) {
    // Polled (5 s) instead of a realtime stream: clients may no longer read
    // the sensitive rides columns, which realtime would still carry.
    return pollingStream<Map<String, dynamic>?>(
      interval: const Duration(seconds: 5),
      fetch: () async {
        final rows = await _client
            .from('rides')
            .select(
              'id,driver_id,driver_name,status,payment_method,'
              'payment_status,cash_collected_at,created_at',
            )
            .eq('order_id', orderId);
        final eligible =
            (rows as List)
                .map((r) => Map<String, dynamic>.from(r as Map))
                .where((r) => r['status'] != 'cancelled')
                .toList()
              ..sort(
                (a, b) => (b['created_at'] as String? ?? '').compareTo(
                  a['created_at'] as String? ?? '',
                ),
              );
        return eligible.isEmpty ? null : eligible.first;
      },
      changed: (a, b) {
        if (a == null || b == null) return a != b;
        return jsonEncode(a) != jsonEncode(b);
      },
    ).map((row) => row == null ? null : OrderDeliveryRide.fromRow(row));
  }
}

class DeliveryException implements Exception {
  DeliveryException(this.reason);
  final String reason;
  @override
  String toString() => 'DeliveryException($reason)';
}
