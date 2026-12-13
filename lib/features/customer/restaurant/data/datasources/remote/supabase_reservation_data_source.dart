import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/booking_refusal.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/reservation.dart';

final supabaseReservationDataSourceProvider =
    Provider<SupabaseReservationDataSource>((ref) {
      return SupabaseReservationDataSource(ref.watch(supabaseClientProvider));
    });

String reservationInstantParam(DateTime t) => t.toUtc().toIso8601String();

DateTime parseReservationInstant(String raw) => DateTime.parse(raw).toLocal();

class SupabaseReservationDataSource {
  SupabaseReservationDataSource(this._client, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final SupabaseClient _client;
  final DateTime Function() _clock;

  String? get _userId => _client.auth.currentUser?.id;

  Reservation _fromRow(Map<String, dynamic> row) => Reservation(
    id: row['id'] as String,
    userId: row['user_id'] as String,
    merchantId: row['merchant_id'] as String,
    branchId: row['branch_id'] as String?,
    partySize: row['party_size'] as int,
    reservationTime: parseReservationInstant(row['reservation_time'] as String),
    specialRequests: row['special_requests'] as String?,
    tableNumber: row['table_number'] as String?,
    durationMinutes: row['duration_minutes'] as int? ?? 120,
    status: ReservationStatus.values.firstWhere(
      (s) => s.name == row['status'],
      orElse: () => ReservationStatus.pending,
    ),
    createdAt: parseReservationInstant(row['created_at'] as String),
  );

  Future<List<Reservation>> getReservations(
    String merchantId, {
    ReservationStatus? status,
  }) async {
    var query = _client
        .from('reservations')
        .select()
        .eq('merchant_id', merchantId);
    if (status != null) query = query.eq('status', status.name);
    final data = await query.order('reservation_time', ascending: false);
    return (data as List)
        .map((r) => _fromRow(r as Map<String, dynamic>))
        .toList();
  }

  Future<List<Reservation>> getUserReservations(
    String userId, {
    ReservationStatus? status,
  }) async {
    var query = _client.from('reservations').select().eq('user_id', userId);
    if (status != null) query = query.eq('status', status.name);
    final data = await query.order('reservation_time', ascending: false);
    return (data as List)
        .map((r) => _fromRow(r as Map<String, dynamic>))
        .toList();
  }

  Future<Reservation?> getReservationById(String id) async {
    final data = await _client
        .from('reservations')
        .select()
        .eq('id', id)
        .maybeSingle();
    return data != null ? _fromRow(data) : null;
  }

  Future<Reservation> createReservation(Reservation reservation) async {
    final userId = _userId;
    if (userId == null) throw Exception('User not authenticated');
    // 604: creation goes through the create_reservation RPC only. Direct
    // INSERT into reservations is revoked from authenticated. The RPC binds
    // the reservation to auth.uid(), ignores the client-supplied status and
    // tableNumber (status is always 'pending'; there is no restaurant_tables
    // inventory anywhere in the repo, so no real table can be assigned and
    // the server stores NULL instead of the fabricated 'T..' labels),
    // checks the slot server-side, and dedupes on the idempotency key.
    final res = await _client.rpc(
      'create_reservation',
      params: {
        'p_merchant_id': reservation.merchantId,
        'p_reservation_time': reservationInstantParam(
          reservation.reservationTime,
        ),
        'p_party_size': reservation.partySize,
        'p_special_requests': reservation.specialRequests,
        'p_branch_id': reservation.branchId,
        'p_idempotency_key':
            '${userId}_${reservation.merchantId}_${DateTime.now().microsecondsSinceEpoch}',
      },
    );
    final map = res as Map<String, dynamic>;
    if (map['ok'] != true) {
      throw BookingRefusal('${map['code']}');
    }
    return _fromRow(Map<String, dynamic>.from(map['reservation'] as Map));
  }

  Future<Reservation> updateReservation(
    String id,
    ReservationStatus status,
  ) async {
    final data = await _client
        .from('reservations')
        .update({'status': status.name})
        .eq('id', id)
        .select()
        .single();
    return _fromRow(data);
  }

  Future<Reservation> modifyReservation({
    required String reservationId,
    int? partySize,
    DateTime? reservationTime,
    String? specialRequests,
    String? tableNumber,
  }) async {
    final update = <String, dynamic>{};
    if (partySize != null) update['party_size'] = partySize;
    if (reservationTime != null) {
      update['reservation_time'] = reservationInstantParam(reservationTime);
    }
    if (specialRequests != null) update['special_requests'] = specialRequests;
    if (tableNumber != null) update['table_number'] = tableNumber;
    if (update.isEmpty) return (await getReservationById(reservationId))!;
    final data = await _client
        .from('reservations')
        .update(update)
        .eq('id', reservationId)
        .select()
        .single();
    return _fromRow(data);
  }

  Future<Reservation> cancelReservation(
    String reservationId, {
    String? reason,
  }) async {
    final update = <String, dynamic>{
      'status': ReservationStatus.cancelled.name,
    };
    if (reason != null) update['special_requests'] = 'CANCELLED: $reason';
    final data = await _client
        .from('reservations')
        .update(update)
        .eq('id', reservationId)
        .select()
        .single();
    return _fromRow(data);
  }

  Future<List<ReservationSlot>> getAvailableSlots({
    required String merchantId,
    required DateTime date,
    required int partySize,
    String? branchId,
  }) async {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    var query = _client
        .from('reservations')
        .select()
        .eq('merchant_id', merchantId)
        .gte('reservation_time', reservationInstantParam(dayStart))
        .lt('reservation_time', reservationInstantParam(dayEnd))
        .not('status', 'eq', 'cancelled');
    if (branchId != null) query = query.eq('branch_id', branchId);
    final data = await query;
    final bookedTimes = (data as List)
        .map((r) => parseReservationInstant(r['reservation_time'] as String))
        .toList();
    final now = _clock();
    final slots = <ReservationSlot>[];
    for (var hour = 10; hour < 23; hour++) {
      for (var minute = 0; minute < 60; minute += 30) {
        final slotTime = DateTime(
          date.year,
          date.month,
          date.day,
          hour,
          minute,
        );
        final isBooked = bookedTimes.any(
          (bt) => bt.difference(slotTime).abs() < const Duration(minutes: 90),
        );
        slots.add(
          ReservationSlot(
            time: slotTime,
            tableNumber: 'T${hour - 10}-${minute == 0 ? "A" : "B"}',
            capacity: partySize,
            isAvailable: !isBooked && slotTime.isAfter(now),
          ),
        );
      }
    }
    return slots;
  }
}
