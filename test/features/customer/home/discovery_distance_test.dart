import 'dart:async';

import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Origin: central Cairo. One degree of latitude is about 111 km.
const _lat = 30.0;
const _lon = 31.0;

DiscoveryEntry _m(String id, double? dLat, {double dLon = 0}) =>
    MerchantDiscoveryEntry(
      Merchant(
        id: id,
        name: id,
        type: MerchantType.other,
        latitude: dLat == null ? 0 : _lat + dLat,
        longitude: dLat == null ? 0 : _lon + dLon,
        createdAt: DateTime(2026),
      ),
    );

DiscoveryEntry _p(String id, double? dLat) => ProviderDiscoveryEntry(
  ServiceProvider(
    id: id,
    name: id,
    categoryType: ServiceCategoryType.doctor,
    latitude: dLat == null ? null : _lat + dLat,
    longitude: dLat == null ? null : _lon,
    createdAt: DateTime(2026),
  ),
);

List<String> _ids(DiscoveryPlacement p) => [
  for (final e in p.entries) discoveryKey(e),
];

DiscoveryPlacement _place(List<DiscoveryEntry> e, {double radius = 15}) =>
    placeByDistance(
      entries: e,
      originLat: _lat,
      originLon: _lon,
      radiusKm: radius,
    );

void main() {
  placementTests();
  test('haversine: one degree of latitude is about 111 km, zero is zero', () {
    expect(haversineKm(30, 31, 31, 31), closeTo(111.2, 0.3));
    expect(haversineKm(30, 31, 30, 31), 0);
  });

  test('0,0 and out-of-range points are not coordinates', () {
    expect(hasCoordinates(0, 0), isFalse);
    expect(hasCoordinates(null, 31), isFalse);
    expect(hasCoordinates(91, 31), isFalse);
    expect(hasCoordinates(30, 31), isTrue);
    expect(hasCoordinates(0, 31), isTrue);
  });

  test('three or more inside the radius: only those, nearest first', () {
    final p = _place([
      _m('far', 1), // ~111 km
      _m('c', 0.09), // ~10 km
      _m('a', 0.01), // ~1.1 km
      _m('b', 0.05), // ~5.6 km
      _m('d', 0.12), // ~13 km
    ]);
    expect(_ids(p), ['m:a', 'm:b', 'm:c', 'm:d']);
    expect(p.widened, isFalse);
    expect(p.distanceKm['m:a'], closeTo(1.11, 0.05));
    expect(p.distanceKm['m:far'], closeTo(111.2, 0.3));
  });

  test('fewer than three inside: nearest ten with real distances', () {
    final p = _place([
      for (var i = 0; i < 12; i++) _m('s$i', 0.5 + i * 0.1), // 55 km and up
      _m('near', 0.01),
    ]);
    expect(p.widened, isTrue);
    expect(p.entries, hasLength(10));
    expect(_ids(p).first, 'm:near');
    expect(_ids(p)[1], 's0'.replaceFirst('s', 'm:s'));
    expect(p.distanceKm['m:s0'], greaterThan(15));
  });

  test('exactly three inside is not widened', () {
    final p = _place([_m('a', 0.01), _m('b', 0.02), _m('c', 0.03), _m('x', 2)]);
    expect(_ids(p), ['m:a', 'm:b', 'm:c']);
    expect(p.widened, isFalse);
  });

  test('widened is false when everything shown is inside the radius', () {
    final p = _place([_m('a', 0.01), _m('b', 0.02)]);
    expect(_ids(p), ['m:a', 'm:b']);
    expect(p.widened, isFalse);
  });

  test('places without coordinates stay at the end, in order, no distance', () {
    final p = _place([
      _m('none1', null),
      _m('b', 0.05),
      _p('none2', null),
      _m('a', 0.01),
      _m('c', 0.02),
    ]);
    expect(_ids(p), ['m:a', 'm:c', 'm:b', 'm:none1', 'p:none2']);
    expect(p.distanceKm.containsKey('m:none1'), isFalse);
    expect(p.distanceKm.containsKey('p:none2'), isFalse);
  });

  test('widening keeps the no-coordinate places too', () {
    final p = _place([_m('only', 0.5), _m('none', null)]);
    expect(_ids(p), ['m:only', 'm:none']);
    expect(p.widened, isTrue);
  });

  test('providers and merchants share one ordering', () {
    final p = _place([_m('m', 0.05), _p('p', 0.01), _m('m2', 0.09)]);
    expect(_ids(p), ['p:p', 'm:m', 'm:m2']);
  });

  test('no known position leaves the list untouched', () {
    final list = [_m('b', 0.05), _m('a', 0.01)];
    final p = placeByDistance(
      entries: list,
      originLat: null,
      originLon: null,
      radiusKm: 15,
    );
    expect(p.entries, list);
    expect(p.distanceKm, isEmpty);
    expect(p.widened, isFalse);
  });

  test('a larger radius admits more places', () {
    final list = [_m('a', 0.01), _m('b', 0.02), _m('c', 0.03), _m('d', 0.4)];
    expect(_ids(_place(list)), ['m:a', 'm:b', 'm:c']);
    expect(_ids(_place(list, radius: 60)), ['m:a', 'm:b', 'm:c', 'm:d']);
  });

  test(
    'distance text: metres under 1 km, one decimal under 10, whole after',
    () {
      expect(formatDistance(0.42).meters, isTrue);
      expect(formatDistance(0.42).value, '420');
      expect(formatDistance(0.004).value, '10');
      expect(formatDistance(4.23).value, '4.2');
      expect(formatDistance(27.4).value, '27');
      expect(formatDistance(27.4).meters, isFalse);
    },
  );
}

class _NeverLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() => Completer<UserLocation?>().future;
}

class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async =>
      const UserLocation(latitude: _lat, longitude: _lon, detailedAddress: 'x');
}

ProviderContainer _container(UserLocationNotifier Function() loc) {
  final c = ProviderContainer(
    overrides: [
      userLocationProvider.overrideWith(loc),
      discoveryBaseEntriesProvider.overrideWith(
        (ref) async => [_m('far', 1), _m('a', 0.01), _m('b', 0.02)],
      ),
      discoveryRadiusKmProvider.overrideWith((ref) async => 15),
      discoveryLocationWaitProvider.overrideWithValue(
        const Duration(milliseconds: 50),
      ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void placementTests() {
  test('a location that never completes shows the plain list after the '
      'wait, not a long spinner', () async {
    final c = _container(_NeverLocation.new);
    final p = await c.read(discoveryPlacementProvider.future);
    expect(_ids(p), ['m:far', 'm:a', 'm:b']);
    expect(p.distanceKm, isEmpty);
    expect(p.widened, isFalse);
  });

  test('a known location places the list', () async {
    final c = _container(_FixedLocation.new);
    final p = await c.read(discoveryPlacementProvider.future);
    expect(_ids(p).first, 'm:a');
    expect(p.distanceKm['m:far'], closeTo(111.2, 0.3));
  });

  test('a point written to the shared location provider (map pick) '
      're-places the list', () async {
    final c = _container(_NeverLocation.new);
    final sub = c.listen(discoveryPlacementProvider, (_, _) {});
    addTearDown(sub.close);
    await c.read(discoveryPlacementProvider.future);
    await c
        .read(userLocationProvider.notifier)
        .setCustomCoordinates(
          latitude: _lat + 1,
          longitude: _lon,
          addressOverride: 'picked',
        );
    final p = await c.read(discoveryPlacementProvider.future);
    expect(_ids(p).first, 'm:far');
  });
}
