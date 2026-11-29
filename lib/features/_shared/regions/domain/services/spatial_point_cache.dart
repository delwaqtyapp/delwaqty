import 'dart:math' as math;

import 'package:delwaqty/features/_shared/regions/domain/entities/spatial_resolution.dart';

/// Keeps the last confident `geo_region_for_point` answers so a device that
/// stays put (or moves a few meters) does not call the server again.
///
/// Only HIGH and MEDIUM answers are kept: a LOW answer is a governorate
/// fallback and must be re-checked on the next fix. A cached answer is reused
/// only for the same depth and tolerance and within [reuseRadiusM] of the
/// point it was resolved for, and only for [ttl].
class SpatialPointCache {
  SpatialPointCache({
    this.reuseRadiusM = 200,
    this.ttl = const Duration(minutes: 10),
    this.maxEntries = 8,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final double reuseRadiusM;
  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _now;
  final List<_Entry> _entries = [];

  /// Rounds a coordinate to 4 decimals (about 11 m), which keeps the request
  /// small and stable while staying far below the polygon simplification.
  static double roundCoord(double value) =>
      (value * 10000).roundToDouble() / 10000;

  SpatialResolution? lookup({
    required double lat,
    required double lon,
    required int maxDepth,
    required double toleranceM,
  }) {
    final now = _now();
    _entries.removeWhere((e) => now.difference(e.at) > ttl);
    for (final e in _entries.reversed) {
      if (e.maxDepth != maxDepth || e.toleranceM != toleranceM) continue;
      if (distanceM(lat, lon, e.lat, e.lon) <= reuseRadiusM) {
        return e.value;
      }
    }
    return null;
  }

  void store({
    required double lat,
    required double lon,
    required int maxDepth,
    required double toleranceM,
    required SpatialResolution? value,
  }) {
    if (value == null || value.regionId == null) return;
    if (!value.confidence.mayAutoPersist) return;
    _entries.add(_Entry(lat, lon, maxDepth, toleranceM, value, _now()));
    while (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
  }

  void clear() => _entries.clear();

  /// Haversine distance in meters.
  static double distanceM(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = _rad(lat2 - lat1);
    final dLon = _rad(lon2 - lon1);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(_rad(lat1)) *
            math.cos(_rad(lat2)) *
            math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(a)));
  }

  static double _rad(double deg) => deg * math.pi / 180;
}

class _Entry {
  _Entry(
    this.lat,
    this.lon,
    this.maxDepth,
    this.toleranceM,
    this.value,
    this.at,
  );
  final double lat;
  final double lon;
  final int maxDepth;
  final double toleranceM;
  final SpatialResolution value;
  final DateTime at;
}
