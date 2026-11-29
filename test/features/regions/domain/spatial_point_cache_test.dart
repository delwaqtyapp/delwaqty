import 'package:delwaqty/features/_shared/regions/domain/entities/spatial_resolution.dart';
import 'package:delwaqty/features/_shared/regions/domain/services/spatial_point_cache.dart';
import 'package:flutter_test/flutter_test.dart';

SpatialResolution _res(GeoConfidence c, {String? id = 'r1'}) =>
    SpatialResolution(regionId: id, confidence: c);

void main() {
  var now = DateTime(2026, 11, 30, 12);
  late SpatialPointCache cache;

  setUp(() {
    now = DateTime(2026, 11, 30, 12);
    cache = SpatialPointCache(now: () => now);
  });

  test('roundCoord keeps 4 decimals', () {
    expect(SpatialPointCache.roundCoord(30.73614999), 30.7361);
    expect(SpatialPointCache.roundCoord(31.30606), 31.3061);
    expect(SpatialPointCache.roundCoord(29.98), 29.98);
  });

  test('distanceM is about 111 km per degree of latitude', () {
    final d = SpatialPointCache.distanceM(30, 31, 31, 31);
    expect(d, closeTo(111195, 300));
  });

  test('village depth reuses only within 40 m', () {
    cache.store(
      lat: 30.7361,
      lon: 31.3060,
      maxDepth: 3,
      toleranceM: 25000,
      value: _res(GeoConfidence.high),
    );
    // about 22 m north
    expect(
      cache.lookup(lat: 30.7363, lon: 31.3060, maxDepth: 3, toleranceM: 25000),
      isNotNull,
    );
    // about 110 m north: a different village could be there
    expect(
      cache.lookup(lat: 30.7371, lon: 31.3060, maxDepth: 3, toleranceM: 25000),
      isNull,
    );
  });

  test('coarser depth reuses within 200 m, not beyond', () {
    cache.store(
      lat: 30.7361,
      lon: 31.3060,
      maxDepth: 2,
      toleranceM: 25000,
      value: _res(GeoConfidence.high),
    );
    expect(
      cache.lookup(lat: 30.7371, lon: 31.3060, maxDepth: 2, toleranceM: 25000),
      isNotNull,
    );
    expect(
      cache.lookup(lat: 30.7391, lon: 31.3060, maxDepth: 2, toleranceM: 25000),
      isNull,
    );
  });

  test('returns the nearest stored answer, not the newest', () {
    cache.store(
      lat: 30.7361,
      lon: 31.3060,
      maxDepth: 3,
      toleranceM: 25000,
      value: _res(GeoConfidence.high, id: 'near'),
    );
    cache.store(
      lat: 30.73640,
      lon: 31.3060,
      maxDepth: 3,
      toleranceM: 25000,
      value: _res(GeoConfidence.high, id: 'newer-farther'),
    );
    final hit = cache.lookup(
      lat: 30.73615,
      lon: 31.3060,
      maxDepth: 3,
      toleranceM: 25000,
    );
    expect(hit!.regionId, 'near');
  });

  test('does not reuse across a different depth or tolerance', () {
    cache.store(
      lat: 30.7361,
      lon: 31.3060,
      maxDepth: 3,
      toleranceM: 25000,
      value: _res(GeoConfidence.high),
    );
    expect(
      cache.lookup(lat: 30.7361, lon: 31.3060, maxDepth: 2, toleranceM: 25000),
      isNull,
    );
    expect(
      cache.lookup(lat: 30.7361, lon: 31.3060, maxDepth: 3, toleranceM: 1000),
      isNull,
    );
  });

  test('expires after the ttl', () {
    cache.store(
      lat: 1,
      lon: 1,
      maxDepth: 3,
      toleranceM: 1,
      value: _res(GeoConfidence.medium),
    );
    now = now.add(const Duration(minutes: 11));
    expect(cache.lookup(lat: 1, lon: 1, maxDepth: 3, toleranceM: 1), isNull);
  });

  test('never caches LOW, invalid, unresolved or null answers', () {
    for (final v in [
      _res(GeoConfidence.low),
      _res(GeoConfidence.invalid),
      _res(GeoConfidence.high, id: null),
      null,
    ]) {
      cache.store(lat: 1, lon: 1, maxDepth: 3, toleranceM: 1, value: v);
    }
    expect(cache.lookup(lat: 1, lon: 1, maxDepth: 3, toleranceM: 1), isNull);
  });

  test('keeps at most maxEntries, dropping the oldest', () {
    final small = SpatialPointCache(maxEntries: 2, now: () => now);
    for (var i = 0; i < 3; i++) {
      small.store(
        lat: 10.0 + i,
        lon: 10,
        maxDepth: 3,
        toleranceM: 1,
        value: _res(GeoConfidence.high, id: 'r$i'),
      );
    }
    expect(small.lookup(lat: 10, lon: 10, maxDepth: 3, toleranceM: 1), isNull);
    expect(
      small.lookup(lat: 12, lon: 10, maxDepth: 3, toleranceM: 1)?.regionId,
      'r2',
    );
  });

  test('approx survives toJson/fromJson and the RPC mapping', () {
    final r = SpatialResolution(
      regionId: 'v1',
      confidence: GeoConfidence.approx,
      distanceM: 3200,
    );
    expect(
      SpatialResolution.fromJson(r.toJson()).confidence,
      GeoConfidence.approx,
    );
    expect(
      SpatialResolution.fromRpc({'region_id': 'v1', 'confidence': 'APPROX'})
          .confidence,
      GeoConfidence.approx,
    );
    expect(GeoConfidence.approx.mayAutoPersist, isFalse);
  });
}
