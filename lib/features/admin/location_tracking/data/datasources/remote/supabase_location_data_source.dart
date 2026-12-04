import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/admin/location_tracking/domain/entities/location_update.dart';

class SupabaseLocationDataSource {
  SupabaseLocationDataSource(this._client);
  final SupabaseClient _client;

  /// The live positions live in `driver_locations` (one row per driver,
  /// upserted by `driver_update_location` every 45 s while the captain is
  /// online). R4-10: the reads below used to query `location_updates`,
  /// which nothing writes to any more (0 rows), so the admin tracking map
  /// was empty while captains had fresh positions. The mapping is thin on
  /// purpose: a `driver_locations` row has no `id`/`user_id`/`recorded_at`,
  /// so the id is the driver id, the user comes from the `drivers` row,
  /// and the timestamp is `updated_at`. Malformed rows are skipped, not
  /// fatal (same F4 contract as before).
  ///
  /// `driver_locations` keeps only the latest position per driver, so
  /// `getUserLocations` returns at most one row now (no per-driver
  /// history). The legacy `location_updates` write/stream path below is
  /// untouched: nothing in the captain flow writes there, and nothing in
  /// the admin app reads it any more.
  Future<List<LocationUpdate>> getUserLocations(
    String userId, {
    int limit = 50,
  }) async {
    final driverRow = await _driverRowForUser(userId);
    if (driverRow == null) return const [];
    final driverId = driverRow['id'];
    if (driverId is! String) return const [];
    final row = await _driverLocationRow(driverId);
    if (row == null) return const [];
    final update = _fromDriverLocation(row, userId);
    return update == null ? const [] : [update];
  }

  /// Latest ping per driver, most recent first. Previously this returned
  /// one row per ping (the same driver once per ping), filtered to
  /// is_moving only (an online driver waiting at a restaurant was
  /// invisible), with no limit (F2). Malformed rows are skipped, not fatal.
  Future<List<LocationUpdate>> getActiveDrivers() async {
    final sixHoursAgo = DateTime.now()
        .subtract(const Duration(hours: 6))
        .toIso8601String();
    final rows = await _client
        .from('driver_locations')
        .select()
        .gte('updated_at', sixHoursAgo)
        .order('updated_at', ascending: false)
        .limit(200);
    if (rows.isEmpty) return const [];
    final driverIds = <String>[
      for (final row in rows)
        if (row['driver_id'] is String) row['driver_id'] as String,
    ];
    final drivers = await _client
        .from('drivers')
        .select('id, user_id')
        .inFilter('id', driverIds);
    final userByDriver = <String, String>{
      for (final d in drivers)
        if (d['id'] is String && d['user_id'] is String)
          d['id'] as String: d['user_id'] as String,
    };
    final seen = <String>{};
    final latest = <LocationUpdate>[];
    for (final row in rows) {
      final userId = userByDriver[row['driver_id'] as String? ?? ''];
      if (userId == null || !seen.add(userId)) continue;
      final update = _fromDriverLocation(row, userId);
      if (update != null) latest.add(update);
    }
    return latest;
  }

  Future<LocationUpdate?> getLatestLocation(String userId) async {
    final locations = await getUserLocations(userId, limit: 1);
    return locations.isEmpty ? null : locations.first;
  }

  Future<void> upsertLocation(LocationUpdate location) async {
    await _client.from('location_updates').insert(location.toJson());
  }

  Stream<LocationUpdate> locationStream(String userId) {
    return _client
        .from('location_updates')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId)
        .map(
          (rows) => rows
              .map((r) => LocationUpdate.tryFromJson(r))
              .whereType<LocationUpdate>()
              .toList(),
        )
        .expand((list) => list);
  }

  Future<Map<String, dynamic>?> _driverRowForUser(String userId) async {
    return await _client
        .from('drivers')
        .select('id')
        .eq('user_id', userId)
        .limit(1)
        .maybeSingle();
  }

  Future<Map<String, dynamic>?> _driverLocationRow(String driverId) async {
    return await _client
        .from('driver_locations')
        .select()
        .eq('driver_id', driverId)
        .limit(1)
        .maybeSingle();
  }

  static LocationUpdate? _fromDriverLocation(
    Map<String, dynamic> row,
    String userId,
  ) {
    return LocationUpdate.tryFromJson({
      'id': row['driver_id'],
      'user_id': userId,
      'latitude': row['latitude'],
      'longitude': row['longitude'],
      'accuracy': null,
      'speed': row['speed'],
      'heading': row['heading'],
      'is_moving': (row['speed'] is num) && (row['speed'] as num) > 0,
      'recorded_at': row['updated_at'],
    });
  }
}
