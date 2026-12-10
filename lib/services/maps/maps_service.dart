import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/geo_location.dart';
import 'package:delwaqty/services/maps/maps_service_impl.dart';

final mapsServiceProvider = Provider<MapsService>((ref) {
  return MapsServiceImpl();
});

/// Status of a location relative to a geofence.
enum GeofenceStatus {
  /// Location is inside the geofence.
  inside,

  /// Location is outside the geofence.
  outside,

  /// Location is on the boundary of the geofence.
  onBoundary,
}

/// Abstract interface for map services.
///
/// Routing, ETA, nearby search and static map imagery used to live here;
/// they called Google's Maps webservices directly with a client key and
/// were deleted in the Maps REST → backend move (step 3). Navigation
/// launch and geofence checks remain: neither needs a key.
abstract interface class MapsService {
  /// Launches external navigation to [destination] using the device's
  /// default maps application.
  void openNavigation(GeoLocation destination);

  /// Determines whether [location] is inside, outside, or on the boundary
  /// of the specified [geofence] circle.
  GeofenceStatus getGeofenceStatus(
    GeoLocation location, {
    required GeoLocation geofenceCenter,
    required double geofenceRadiusMetres,
  });
}
