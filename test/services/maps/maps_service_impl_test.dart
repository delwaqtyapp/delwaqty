import 'package:delwaqty/features/customer/commerce/domain/entities/geo_location.dart';
import 'package:delwaqty/services/maps/maps_service.dart';
import 'package:delwaqty/services/maps/maps_service_impl.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final maps = MapsServiceImpl();
  tearDownAll(maps.dispose);

  const center = GeoLocation(latitude: 30.0444, longitude: 31.2357);
  // 0.009 degrees of latitude is ~1000.8 m anywhere on Earth.
  const north1km = GeoLocation(latitude: 30.0534, longitude: 31.2357);

  test('a point 1 km away is inside a 1001 m fence', () {
    expect(
      maps.getGeofenceStatus(
        north1km,
        geofenceCenter: center,
        geofenceRadiusMetres: 1001,
      ),
      GeofenceStatus.inside,
    );
  });

  test('a point 1 km away is on the boundary of a 950 m fence', () {
    expect(
      maps.getGeofenceStatus(
        north1km,
        geofenceCenter: center,
        geofenceRadiusMetres: 950,
      ),
      GeofenceStatus.onBoundary,
    );
  });

  test('a point 1 km away is outside a 800 m fence', () {
    expect(
      maps.getGeofenceStatus(
        north1km,
        geofenceCenter: center,
        geofenceRadiusMetres: 800,
      ),
      GeofenceStatus.outside,
    );
  });
}
