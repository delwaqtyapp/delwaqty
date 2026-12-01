import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';

/// Radius used when the platform setting cannot be read (guests, offline,
/// or a server without the column).
const double kDefaultDiscoveryRadiusKm = 15;

/// When fewer than this many places are inside the radius, widen the list.
const int kMinInsideRadius = 3;

/// How many of the nearest places a widened list shows.
const int kWidenedCount = 10;

/// A usable coordinate pair. Rows saved without a location arrive as
/// 0,0 (the merchant mapper defaults a missing value to 0), which is in the
/// ocean and never a real shop, so it counts as "no coordinates".
bool hasCoordinates(double? lat, double? lon) {
  if (lat == null || lon == null) return false;
  if (lat.isNaN || lon.isNaN) return false;
  if (lat == 0 && lon == 0) return false;
  return lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180;
}

/// Great-circle distance in kilometres.
double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const earthKm = 6371.0088;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * earthKm * math.asin(math.min(1, math.sqrt(a.toDouble())));
}

/// Stable key for a discovery entry, used to look its distance up.
String discoveryKey(DiscoveryEntry e) => switch (e) {
  MerchantDiscoveryEntry(:final merchant) => 'm:${merchant.id}',
  ProviderDiscoveryEntry(:final provider) => 'p:${provider.id}',
};

({double? lat, double? lon}) _coords(DiscoveryEntry e) => switch (e) {
  MerchantDiscoveryEntry(:final merchant) => (
    lat: merchant.latitude,
    lon: merchant.longitude,
  ),
  ProviderDiscoveryEntry(:final provider) => (
    lat: provider.latitude,
    lon: provider.longitude,
  ),
};

class DiscoveryPlacement {
  const DiscoveryPlacement({
    required this.entries,
    required this.distanceKm,
    required this.widened,
  });

  /// Nothing known about the user's position: the list is unchanged.
  const DiscoveryPlacement.unplaced(this.entries)
    : distanceKm = const {},
      widened = false;

  final List<DiscoveryEntry> entries;

  /// Distance per [discoveryKey] for every place with coordinates (also the
  /// ones the radius hides, so other lists can label theirs); places without
  /// coordinates are absent.
  final Map<String, double> distanceKm;

  /// True when fewer than [kMinInsideRadius] places were inside the radius,
  /// so the nearest [kWidenedCount] are shown with their real distances.
  final bool widened;
}

/// Orders [entries] by distance from the user and applies the radius.
///
/// - Places inside [radiusKm] come first, nearest first.
/// - Fewer than [kMinInsideRadius] inside: show the nearest [kWidenedCount]
///   instead (still nearest first, [DiscoveryPlacement.widened] is true).
/// - Places with no coordinates are never dropped: they keep their original
///   order after the located ones and carry no distance.
/// - Without a user position the list is returned as is.
DiscoveryPlacement placeByDistance({
  required List<DiscoveryEntry> entries,
  required double? originLat,
  required double? originLon,
  required double radiusKm,
}) {
  if (!hasCoordinates(originLat, originLon)) {
    return DiscoveryPlacement.unplaced(entries);
  }
  final located = <(DiscoveryEntry, double)>[];
  final unlocated = <DiscoveryEntry>[];
  for (final e in entries) {
    final c = _coords(e);
    if (hasCoordinates(c.lat, c.lon)) {
      located.add((e, haversineKm(originLat!, originLon!, c.lat!, c.lon!)));
    } else {
      unlocated.add(e);
    }
  }
  // List.sort is not stable: break ties by the original index.
  final index = {for (var i = 0; i < entries.length; i++) entries[i]: i};
  located.sort((a, b) {
    final c = a.$2.compareTo(b.$2);
    return c != 0 ? c : index[a.$1]!.compareTo(index[b.$1]!);
  });
  final inside = located.where((r) => r.$2 <= radiusKm).toList();
  final widened = inside.length < kMinInsideRadius;
  final shown = widened ? located.take(kWidenedCount).toList() : inside;
  return DiscoveryPlacement(
    entries: [for (final r in shown) r.$1, ...unlocated],
    distanceKm: {for (final r in located) discoveryKey(r.$1): r.$2},
    widened: widened && shown.any((r) => r.$2 > radiusKm),
  );
}

/// "850 m" under a kilometre, "4.2 km" up to 10 km, "27 km" beyond.
/// Returns the number and unit separately so the caller localises the unit.
({String value, bool meters}) formatDistance(double km) {
  if (km < 1) {
    final m = (km * 1000 / 10).round() * 10;
    return (value: '${m < 10 ? 10 : m}', meters: true);
  }
  return (
    value: km < 10 ? km.toStringAsFixed(1) : km.round().toString(),
    meters: false,
  );
}

/// The discovery radius from platform_public_config (the narrow public view of
/// platform_settings), 15 km when it cannot be read (a server without the view
/// or column answers an error). A value that is not a positive number also falls back.
final discoveryRadiusKmProvider = FutureProvider<double>((ref) async {
  try {
    final row = await Supabase.instance.client
        .from('platform_public_config')
        .select('discovery_radius_km')
        .eq('id', 'default')
        .maybeSingle();
    final v = (row?['discovery_radius_km'] as num?)?.toDouble();
    return (v != null && v > 0) ? v : kDefaultDiscoveryRadiusKm;
  } catch (_) {
    return kDefaultDiscoveryRadiusKm;
  }
});

/// How long the nearby list waits for a location before showing the plain
/// list. The location request can show the permission prompt and run up to
/// [locationRequestCap]; the list must not sit behind that.
final discoveryLocationWaitProvider = Provider<Duration>(
  (_) => const Duration(seconds: 3),
);

/// The discovery list placed around the user (radius, widening, distances).
/// With no known position it is the plain list. Watching the location state
/// re-places the list as soon as a fix (or a map-picked point, which writes
/// the same provider the header reads) arrives after the wait.
final discoveryPlacementProvider = FutureProvider<DiscoveryPlacement>((
  ref,
) async {
  final base = await ref.watch(discoveryBaseEntriesProvider.future);
  final radius = await ref.watch(discoveryRadiusKmProvider.future);
  final locState = ref.read(userLocationProvider);
  final UserLocation? location;
  if (locState.hasValue) {
    location = locState.value;
  } else if (locState.hasError) {
    location = null;
  } else {
    location = await withDeadline<UserLocation?>(
      ref.read(userLocationProvider.future),
      ref.read(discoveryLocationWaitProvider),
      null,
    );
  }
  // Subscribed after the wait on purpose: a fix arriving during the wait is
  // already in [location], and one arriving later re-places the list. Watching
  // before the await would invalidate this build mid-flight.
  ref.watch(userLocationProvider);
  return placeByDistance(
    entries: base,
    originLat: location?.latitude,
    originLon: location?.longitude,
    radiusKm: radius,
  );
});
