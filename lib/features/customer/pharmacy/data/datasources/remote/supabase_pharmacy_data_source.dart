import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';

final supabasePharmacyDataSourceProvider = Provider<SupabasePharmacyDataSource>(
  (ref) {
    return SupabasePharmacyDataSource(
      ref.watch(supabaseClientProvider),
      ref.watch(loggerProvider),
    );
  },
);

/// Reads the pharmacy directory.
///
/// Pharmacies are merchants with `type = 'pharmacy'`, and the customer reads
/// them through `merchants_public` (449), the active-merchant browse view that
/// already publishes `phone` by product decision. Nothing here reads products:
/// a pharmacy in this app has no catalogue, because the pharmacy prices and
/// dispenses at its own counter.
class SupabasePharmacyDataSource {
  SupabasePharmacyDataSource(this._client, this._logger);

  final SupabaseClient _client;
  final AppLogger _logger;

  static const String _tableName = 'merchants_public';

  /// Only columns `merchants_public` actually has. Selecting anything else
  /// would fail the whole read on a server that has not caught up.
  static const List<String> _columns = [
    'id',
    'name',
    'type',
    'status',
    'phone',
    'address',
    'latitude',
    'longitude',
    'logo_url',
    'is_open',
  ];

  Future<List<Pharmacy>> getPharmacies({int limit = 100}) async {
    try {
      final data = await _client
          .from(_tableName)
          .select(_columns.join(', '))
          .eq('type', 'pharmacy')
          .eq('status', 'active')
          // Open counters first, then by name: the customer sorts by distance
          // on the device (see placePharmaciesByDistance), so the server only
          // has to give a stable, sensible order for the unplaced case.
          .order('is_open', ascending: false)
          .order('name')
          .limit(limit);
      return [
        for (final row in data as List)
          Pharmacy.fromRow(Map<String, dynamic>.from(row as Map)),
      ];
    } catch (e, stack) {
      _logger.e('Failed to load pharmacies', e, stack);
      rethrow;
    }
  }

  Future<Pharmacy?> getPharmacyById(String id) async {
    try {
      final data = await _client
          .from(_tableName)
          .select(_columns.join(', '))
          .eq('id', id)
          .eq('type', 'pharmacy')
          .maybeSingle();
      if (data == null) return null;
      return Pharmacy.fromRow(Map<String, dynamic>.from(data));
    } catch (e, stack) {
      _logger.e('Failed to load pharmacy: $id', e, stack);
      rethrow;
    }
  }
}
