import 'dart:math' as math;

/// One drop-off a captain has to make on a run.
///
/// Coordinates come from the ride (`dropoff_latitude` / `dropoff_longitude`).
/// A stop without usable coordinates is still carried so the captain keeps
/// seeing the order; it is simply not routable.
class RouteStop {
  /// Creates a route stop.
  const RouteStop({
    required this.id,
    required this.label,
    this.address = '',
    this.phone,
    this.latitude,
    this.longitude,
  });

  /// Ride id; also the deterministic tie-break when two stops are equidistant.
  final String id;

  /// What the captain reads first: the customer's name.
  final String label;

  /// Drop-off address, shown under [label].
  final String address;

  /// Customer phone, when the captain is allowed to see it.
  final String? phone;

  /// Latitude of the drop-off, when the order carries one.
  final double? latitude;

  /// Longitude of the drop-off, when the order carries one.
  final double? longitude;

  /// Whether this stop can be placed on the map and ordered.
  ///
  /// The rides table stores `0, 0` for an order whose customer never set a
  /// location, so a zero pair is "no location", not the Gulf of Guinea.
  bool get hasLocation {
    final lat = latitude;
    final lon = longitude;
    if (lat == null || lon == null) return false;
    if (lat == 0 && lon == 0) return false;
    if (lat.abs() > 90 || lon.abs() > 180) return false;
    return true;
  }
}

/// One ordered stop plus the distance and estimated time from the point
/// before it (the captain's position for the first leg).
class RouteLeg {
  /// Creates a route leg.
  const RouteLeg({
    required this.stop,
    required this.distanceMetres,
    required this.duration,
  });

  /// The stop this leg ends at.
  final RouteStop stop;

  /// Straight-line distance from the previous point, in metres.
  final double distanceMetres;

  /// Estimated travel time for [distanceMetres] at the planner's speed.
  final Duration duration;
}

/// The ordered run: routable stops in visiting order, then the stops that
/// carry no coordinates.
class PlannedRoute {
  /// Creates a planned route.
  const PlannedRoute({
    required this.legs,
    required this.unlocated,
    required this.totalDistanceMetres,
    required this.totalDuration,
  });

  /// An empty plan, used before the first delivery loads.
  static const PlannedRoute empty = PlannedRoute(
    legs: <RouteLeg>[],
    unlocated: <RouteStop>[],
    totalDistanceMetres: 0,
    totalDuration: Duration.zero,
  );

  /// Routable stops, in the order they should be visited.
  final List<RouteLeg> legs;

  /// Stops with no usable coordinates, in the order they arrived.
  final List<RouteStop> unlocated;

  /// Sum of the leg distances, in metres.
  final double totalDistanceMetres;

  /// Sum of the leg estimates.
  final Duration totalDuration;

  /// Whether there is nothing to show.
  bool get isEmpty => legs.isEmpty && unlocated.isEmpty;

  /// The stop the captain should drive to now, or null when none is routable.
  RouteStop? get nextStop => legs.isEmpty ? null : legs.first.stop;
}

/// Orders the stops of one run on the device.
///
/// There is no paid routing service in this app, so the plan is built from
/// straight-line (haversine) distances: nearest neighbour from the captain's
/// current position, then a bounded 2-opt pass that removes crossings. That
/// gives a stable, sensible order for the handful of stops one captain
/// carries, and costs a few hundred distance calls at most.
class StopRoutePlanner {
  /// Creates a planner. [averageSpeedKmh] turns distance into a time
  /// estimate; it is a stated assumption, not a measurement.
  const StopRoutePlanner({this.averageSpeedKmh = defaultAverageSpeedKmh});

  /// Default city speed for a motorbike captain, in km/h.
  static const double defaultAverageSpeedKmh = 25;

  /// Above this many stops the local search is skipped: a captain never
  /// carries that many, and an old phone should not pay for it.
  static const int maxOptimisedStops = 12;

  /// Maximum improvement passes over the order.
  static const int maxImprovementPasses = 20;

  /// A move is only taken when it saves more than this, in metres, so the
  /// search cannot oscillate between two equal-length orders.
  static const double _improvementMarginMetres = 0.5;

  /// Mean earth radius in metres.
  static const double earthRadiusMetres = 6371000;

  /// The speed used to estimate travel time, in km/h.
  final double averageSpeedKmh;

  /// Orders [stops] into a visiting sequence.
  ///
  /// [fromLatitude] / [fromLongitude] is where the captain is now. When it is
  /// missing the run starts from the first routable stop in input order.
  PlannedRoute plan({
    required List<RouteStop> stops,
    double? fromLatitude,
    double? fromLongitude,
  }) {
    if (stops.isEmpty) return PlannedRoute.empty;

    final routable = <RouteStop>[
      for (final stop in stops)
        if (stop.hasLocation) stop,
    ];
    final unlocated = <RouteStop>[
      for (final stop in stops)
        if (!stop.hasLocation) stop,
    ];
    if (routable.isEmpty) {
      return PlannedRoute(
        legs: const <RouteLeg>[],
        unlocated: unlocated,
        totalDistanceMetres: 0,
        totalDuration: Duration.zero,
      );
    }

    final hasStart =
        fromLatitude != null &&
        fromLongitude != null &&
        !(fromLatitude == 0 && fromLongitude == 0);
    final startLat = hasStart ? fromLatitude : routable.first.latitude!;
    final startLon = hasStart ? fromLongitude : routable.first.longitude!;

    final ordered = _nearestNeighbour(
      routable,
      startLat: startLat,
      startLon: startLon,
    );
    if (ordered.length > 3 && ordered.length <= maxOptimisedStops) {
      _improve(ordered, startLat: startLat, startLon: startLon);
    }

    final legs = <RouteLeg>[];
    var totalMetres = 0.0;
    var totalSeconds = 0;
    var previousLat = startLat;
    var previousLon = startLon;
    for (final stop in ordered) {
      final metres = distanceMetresBetween(
        previousLat,
        previousLon,
        stop.latitude!,
        stop.longitude!,
      );
      final duration = estimateDuration(metres);
      totalMetres += metres;
      totalSeconds += duration.inSeconds;
      legs.add(
        RouteLeg(stop: stop, distanceMetres: metres, duration: duration),
      );
      previousLat = stop.latitude!;
      previousLon = stop.longitude!;
    }

    return PlannedRoute(
      legs: legs,
      unlocated: unlocated,
      totalDistanceMetres: totalMetres,
      totalDuration: Duration(seconds: totalSeconds),
    );
  }

  /// Travel time for [metres] at [averageSpeedKmh].
  Duration estimateDuration(double metres) {
    if (metres <= 0 || averageSpeedKmh <= 0) return Duration.zero;
    final metresPerSecond = averageSpeedKmh * 1000 / 3600;
    return Duration(seconds: (metres / metresPerSecond).round());
  }

  /// Great-circle distance in metres between two points (haversine).
  static double distanceMetresBetween(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = _radians(lat2 - lat1);
    final dLon = _radians(lon2 - lon1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_radians(lat1)) *
            math.cos(_radians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusMetres * c;
  }

  /// Greedy nearest neighbour, ties broken by stop id so the order is stable.
  List<RouteStop> _nearestNeighbour(
    List<RouteStop> stops, {
    required double startLat,
    required double startLon,
  }) {
    final remaining = List<RouteStop>.of(stops);
    final ordered = <RouteStop>[];
    var currentLat = startLat;
    var currentLon = startLon;
    while (remaining.isNotEmpty) {
      var bestIndex = 0;
      var bestDistance = double.infinity;
      for (var i = 0; i < remaining.length; i++) {
        final candidate = remaining[i];
        final distance = distanceMetresBetween(
          currentLat,
          currentLon,
          candidate.latitude!,
          candidate.longitude!,
        );
        final closer = distance < bestDistance - 0.5;
        final tie =
            (distance - bestDistance).abs() <= 0.5 &&
            candidate.id.compareTo(remaining[bestIndex].id) < 0;
        if (closer || tie) {
          bestIndex = i;
          bestDistance = distance;
        }
      }
      final next = remaining.removeAt(bestIndex);
      ordered.add(next);
      currentLat = next.latitude!;
      currentLon = next.longitude!;
    }
    return ordered;
  }

  /// Local search: reverse segments (2-opt) and move single stops (or-opt)
  /// while either shortens the run. The start is fixed and the last stop is
  /// free, which is what a delivery run actually is. First improvement wins,
  /// so an old phone never pays for a full best-improvement sweep.
  void _improve(
    List<RouteStop> order, {
    required double startLat,
    required double startLon,
  }) {
    var current = _length(order, startLat: startLat, startLon: startLon);
    var changed = true;
    var passes = 0;
    while (changed && passes < maxImprovementPasses) {
      changed = false;
      passes++;

      // 2-opt: reverse order[i..j].
      for (var i = 0; i < order.length - 1 && !changed; i++) {
        for (var j = i + 1; j < order.length; j++) {
          final candidate = List<RouteStop>.of(order);
          candidate.replaceRange(i, j + 1, order.sublist(i, j + 1).reversed);
          final length = _length(
            candidate,
            startLat: startLat,
            startLon: startLon,
          );
          if (length < current - _improvementMarginMetres) {
            order
              ..clear()
              ..addAll(candidate);
            current = length;
            changed = true;
            break;
          }
        }
      }
      if (changed) continue;

      // Or-opt: take one stop out and put it back somewhere else.
      for (var from = 0; from < order.length && !changed; from++) {
        for (var to = 0; to < order.length; to++) {
          if (to == from) continue;
          final candidate = List<RouteStop>.of(order);
          final moved = candidate.removeAt(from);
          candidate.insert(to, moved);
          final length = _length(
            candidate,
            startLat: startLat,
            startLon: startLon,
          );
          if (length < current - _improvementMarginMetres) {
            order
              ..clear()
              ..addAll(candidate);
            current = length;
            changed = true;
            break;
          }
        }
      }
    }
  }

  double _length(
    List<RouteStop> order, {
    required double startLat,
    required double startLon,
  }) {
    var total = 0.0;
    var previousLat = startLat;
    var previousLon = startLon;
    for (final stop in order) {
      total += distanceMetresBetween(
        previousLat,
        previousLon,
        stop.latitude!,
        stop.longitude!,
      );
      previousLat = stop.latitude!;
      previousLon = stop.longitude!;
    }
    return total;
  }

  static double _radians(double degrees) => degrees * math.pi / 180;
}
