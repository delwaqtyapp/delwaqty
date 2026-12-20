import 'dart:async';

import 'package:delwaqty/core/errors/commission_rate_reporting.dart';
import 'package:delwaqty/core/net/read_timeout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

import '../../domain/entities/service_category.dart';
import '../../domain/entities/service_provider.dart';
import '../../domain/entities/service_booking.dart';
import '../../domain/repositories/service_booking_repository.dart';

class ServiceBookingRepositoryImpl implements ServiceBookingRepository {
  ServiceBookingRepositoryImpl(this._client);
  final SupabaseClient _client;

  @override
  Future<List<ServiceCategory>> getCategories() async {
    final response = await _client
        .from('service_categories')
        .select()
        .eq('is_active', true)
        .order('name_en')
        .withCustomerReadTimeout();
    return (response as List)
        .map((json) => ServiceCategory.fromJson(json))
        .toList();
  }

  @override
  Future<List<ServiceProvider>> getProviders({
    ServiceCategoryType? categoryType,
    String? city,
  }) async {
    // 397: read through the resolver-backed view so an inherited NULL
    // hourly shows the live category rate, matching booking truth.
    var query = _client
        .from('service_providers_with_effective_pricing')
        .select();
    if (categoryType != null) {
      query = query.eq('category_type', categoryType.name);
    }
    if (city != null) {
      query = query.eq('city', city);
    }
    final response = await query
        .eq('is_available', true)
        .order('rating', ascending: false)
        .withCustomerReadTimeout();
    // Honest catalog: never substitute other categories or re-stamp
    // category_type. An empty list renders the no-providers empty state.
    return (response as List)
        .map((json) => ServiceProvider.fromJson(json))
        .toList();
  }

  @override
  Future<ServiceProvider?> getProvider(String id) async {
    final response = await _client
        .from('service_providers_with_effective_pricing')
        .select()
        .eq('id', id)
        .maybeSingle()
        .withCustomerReadTimeout();
    if (response == null) return null;
    return ServiceProvider.fromJson(response);
  }

  @override
  Future<List<ServiceBooking>> getUserBookings({String? userId}) async {
    var query = _client.from('service_bookings').select();
    if (userId != null) {
      query = query.eq('user_id', userId);
    }
    final response = await query
        .order('created_at', ascending: false)
        .withCustomerReadTimeout();
    return (response as List)
        .map((json) => ServiceBooking.fromJson(json))
        .toList();
  }

  @override
  Future<ServiceBooking?> getBooking(String id) async {
    final response = await _client
        .from('service_bookings')
        .select()
        .eq('id', id)
        .maybeSingle()
        .withCustomerReadTimeout();
    if (response == null) return null;
    return ServiceBooking.fromJson(response);
  }

  @override
  Future<ServiceBooking> createBooking({
    required String userId,
    required String providerId,
    required String providerName,
    required ServiceCategoryType categoryType,
    String? description,
    required DateTime scheduledDate,
    required String scheduledTime,
    required String address,
    double? addressLatitude,
    double? addressLongitude,
    double? estimatedPrice,
    String? notes,
  }) async {
    // 604: creation goes through the create_service_booking RPC only.
    // Direct INSERT into service_bookings is revoked from authenticated.
    // userId, providerName, categoryType and estimatedPrice stay on the
    // signature for callers but are NOT sent: the RPC binds the booking to
    // auth.uid(), takes the provider name/category from the provider row,
    // and prices from the effective-pricing single source. The idempotency
    // key is fresh per call; the slot unique index is the backstop that
    // stops a retried submit from double-booking the same slot.
    final res = await _client.rpc(
      'create_service_booking',
      params: {
        'p_provider_id': providerId,
        'p_scheduled_date': scheduledDate.toIso8601String().split('T').first,
        'p_scheduled_time': scheduledTime,
        'p_description': description,
        'p_address': address,
        'p_address_latitude': addressLatitude,
        'p_address_longitude': addressLongitude,
        'p_notes': notes,
        'p_idempotency_key':
            '${userId}_${providerId}_${DateTime.now().microsecondsSinceEpoch}',
      },
    );
    final map = res as Map<String, dynamic>;
    if (map['ok'] != true) {
      throw StateError('create_service_booking: ${map['code']}');
    }
    return ServiceBooking.fromJson(
      Map<String, dynamic>.from(map['booking'] as Map),
    );
  }

  @override
  Future<ServiceBooking> updateBookingStatus(
    String id,
    BookingStatus status,
  ) async {
    // The booking guard trigger freezes direct client updates; the
    // role-aware RPC owns every transition.
    final dynamic res;
    try {
      res = await _client.rpc(
        'update_service_booking_status',
        params: {'p_booking_id': id, 'p_status': status.name},
      );
    } catch (e) {
      // The raise rolls the transition back; report it out-of-band
      // (migration 617) without delaying the error.
      if (isCommissionRateMissingError(e)) {
        unawaited(
          reportCommissionRateMissing(
            client: _client,
            kind: 'provider',
            referenceType: 'service_booking',
            referenceId: id,
          ),
        );
      }
      rethrow;
    }
    if (res is Map && res['ok'] != true) {
      if (isCommissionRateMissingError(res['reason'])) {
        unawaited(
          reportCommissionRateMissing(
            client: _client,
            kind: 'provider',
            referenceType: 'service_booking',
            referenceId: id,
          ),
        );
      }
      throw StateError('update_service_booking_status: ${res['reason']}');
    }
    final response = await _client
        .from('service_bookings')
        .select()
        .eq('id', id)
        .single();
    return ServiceBooking.fromJson(response);
  }

  @override
  Future<void> cancelBooking(String id) async {
    final dynamic res;
    try {
      res = await _client.rpc(
        'update_service_booking_status',
        params: {'p_booking_id': id, 'p_status': 'cancelled'},
      );
    } catch (e) {
      if (isCommissionRateMissingError(e)) {
        unawaited(
          reportCommissionRateMissing(
            client: _client,
            kind: 'provider',
            referenceType: 'service_booking',
            referenceId: id,
          ),
        );
      }
      rethrow;
    }
    if (res is Map && res['ok'] != true) {
      if (isCommissionRateMissingError(res['reason'])) {
        unawaited(
          reportCommissionRateMissing(
            client: _client,
            kind: 'provider',
            referenceType: 'service_booking',
            referenceId: id,
          ),
        );
      }
      throw StateError('update_service_booking_status: ${res['reason']}');
    }
  }
}

final serviceBookingRepositoryProvider = Provider<ServiceBookingRepository>((
  ref,
) {
  return ServiceBookingRepositoryImpl(ref.watch(supabaseClientProvider));
});
