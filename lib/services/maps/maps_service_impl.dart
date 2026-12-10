import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/geo_location.dart';
import 'package:delwaqty/services/maps/maps_service.dart';

class MapsServiceImpl implements MapsService {
  @override
  void openNavigation(GeoLocation destination) {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${destination.latitude},${destination.longitude}'
      '&travelmode=driving',
    );
    unawaited(
      launchUrl(uri, mode: LaunchMode.externalApplication).catchError((
        Object e,
      ) {
        debugPrint('Opening navigation failed: $e');
        return false;
      }),
    );
  }

  @override
  GeofenceStatus getGeofenceStatus(
    GeoLocation location, {
    required GeoLocation geofenceCenter,
    required double geofenceRadiusMetres,
  }) {
    final distance = _calculateDistance(
      location.latitude,
      location.longitude,
      geofenceCenter.latitude,
      geofenceCenter.longitude,
    );

    if (distance <= geofenceRadiusMetres) {
      return GeofenceStatus.inside;
    } else if (distance >= geofenceRadiusMetres * 1.2) {
      return GeofenceStatus.outside;
    }
    return GeofenceStatus.onBoundary;
  }

  double _calculateDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    // Haversine formula
    const r = 6371e3; // Earth radius in metres
    final dLat = (lat2 - lat1) * 3.14159 / 180;
    final dLon = (lon2 - lon1) * 3.14159 / 180;
    final a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * 3.14159 / 180) *
            cos(lat2 * 3.14159 / 180) *
            sin(dLon / 2) *
            sin(dLon / 2);
    final c = 2 * asin(sqrt(a));
    return r * c;
  }
}
