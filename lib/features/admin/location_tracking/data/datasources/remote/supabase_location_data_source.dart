import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/admin/location_tracking/domain/entities/location_update.dart';

class SupabaseLocationDataSource {
  SupabaseLocationDataSource(this._client);
  final SupabaseClient _client;

  Future<List<LocationUpdate>> getUserLocations(
    String userId, {
    int limit = 50,
  }) async {
    final rows = await _client
        .from('location_updates')
        .select()
        .eq('user_id', userId)
        .order('recorded_at', ascending: false)
        .limit(limit);
    return rows
        .map((r) => LocationUpdate.tryFromJson(r))
        .whereType<LocationUpdate>()
        .toList();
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
        .from('location_updates')
        .select()
        .gte('recorded_at', sixHoursAgo)
        .order('recorded_at', ascending: false)
        .limit(200);
    final seen = <String>{};
    final latest = <LocationUpdate>[];
    for (final row in rows) {
      final update = LocationUpdate.tryFromJson(row);
      if (update == null || !seen.add(update.userId)) continue;
      latest.add(update);
    }
    return latest;
  }

  Future<LocationUpdate?> getLatestLocation(String userId) async {
    final rows = await _client
        .from('location_updates')
        .select()
        .eq('user_id', userId)
        .order('recorded_at', ascending: false)
        .limit(1);
    if (rows.isEmpty) return null;
    return LocationUpdate.tryFromJson(rows.first);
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
}
