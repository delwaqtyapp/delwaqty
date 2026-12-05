import 'dart:math' as math;

import 'package:delwaqty/features/driver/domain/route/stop_route_planner.dart';
import 'package:flutter_test/flutter_test.dart';

/// Cairo-ish origin used by every case below.
const double _startLat = 30.02;
const double _startLon = 31.22;

RouteStop _stop(
  String id,
  double lat,
  double lon, {
  String? phone,
  String address = '',
}) => RouteStop(
  id: id,
  label: id,
  address: address,
  phone: phone,
  latitude: lat,
  longitude: lon,
);

double _pathLength(List<RouteStop> order) {
  var total = 0.0;
  var lat = _startLat;
  var lon = _startLon;
  for (final stop in order) {
    total += StopRoutePlanner.distanceMetresBetween(
      lat,
      lon,
      stop.latitude!,
      stop.longitude!,
    );
    lat = stop.latitude!;
    lon = stop.longitude!;
  }
  return total;
}

/// Exhaustive best order, used as the oracle for small runs.
double _optimalLength(List<RouteStop> stops) {
  var best = double.infinity;
  void walk(List<RouteStop> remaining, List<RouteStop> prefix) {
    if (remaining.isEmpty) {
      final length = _pathLength(prefix);
      if (length < best) best = length;
      return;
    }
    for (var i = 0; i < remaining.length; i++) {
      final rest = List<RouteStop>.of(remaining)..removeAt(i);
      walk(rest, <RouteStop>[...prefix, remaining[i]]);
    }
  }

  walk(stops, <RouteStop>[]);
  return best;
}

/// Greedy-only order, the baseline the local search has to beat.
double _greedyLength(List<RouteStop> stops) {
  final remaining = List<RouteStop>.of(stops);
  final ordered = <RouteStop>[];
  var lat = _startLat;
  var lon = _startLon;
  while (remaining.isNotEmpty) {
    var bestIndex = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < remaining.length; i++) {
      final distance = StopRoutePlanner.distanceMetresBetween(
        lat,
        lon,
        remaining[i].latitude!,
        remaining[i].longitude!,
      );
      if (distance < bestDistance) {
        bestIndex = i;
        bestDistance = distance;
      }
    }
    final next = remaining.removeAt(bestIndex);
    ordered.add(next);
    lat = next.latitude!;
    lon = next.longitude!;
  }
  return _pathLength(ordered);
}

PlannedRoute _plan(List<RouteStop> stops) => const StopRoutePlanner().plan(
  stops: stops,
  fromLatitude: _startLat,
  fromLongitude: _startLon,
);

void main() {
  const planner = StopRoutePlanner();

  group('distance', () {
    test('one degree of latitude at the equator is about 111 km', () {
      final metres = StopRoutePlanner.distanceMetresBetween(0, 0, 1, 0);
      expect(metres, closeTo(111195, 500));
    });

    test('the same point is zero metres', () {
      expect(StopRoutePlanner.distanceMetresBetween(30.1, 31.3, 30.1, 31.3), 0);
    });

    test('distance is symmetric', () {
      final there = StopRoutePlanner.distanceMetresBetween(
        30.0,
        31.2,
        30.1,
        31.3,
      );
      final back = StopRoutePlanner.distanceMetresBetween(
        30.1,
        31.3,
        30.0,
        31.2,
      );
      expect(there, closeTo(back, 0.001));
    });
  });

  group('time estimate', () {
    test('one kilometre at 25 km/h is 144 seconds', () {
      expect(planner.estimateDuration(1000).inSeconds, 144);
    });

    test('zero distance is zero time', () {
      expect(planner.estimateDuration(0), Duration.zero);
    });

    test('the speed is configurable', () {
      const slow = StopRoutePlanner(averageSpeedKmh: 10);
      expect(slow.estimateDuration(1000).inSeconds, 360);
    });
  });

  group('stops without coordinates', () {
    test('null coordinates are not routable', () {
      const stop = RouteStop(id: 'a', label: 'a');
      expect(stop.hasLocation, isFalse);
    });

    test('the 0,0 placeholder the ride table stores is not routable', () {
      final stop = _stop('a', 0, 0);
      expect(stop.hasLocation, isFalse);
    });

    test('out of range coordinates are not routable', () {
      expect(_stop('a', 91, 31).hasLocation, isFalse);
      expect(_stop('a', 30, 181).hasLocation, isFalse);
    });

    test('a real pair is routable', () {
      expect(_stop('a', 30.05, 31.24).hasLocation, isTrue);
    });
  });

  group('planning', () {
    test('no stops plans nothing', () {
      final plan = _plan(const <RouteStop>[]);
      expect(plan.isEmpty, isTrue);
      expect(plan.legs, isEmpty);
      expect(plan.unlocated, isEmpty);
      expect(plan.nextStop, isNull);
      expect(plan.totalDistanceMetres, 0);
    });

    test(
      'stops without coordinates are kept aside, in the order they came',
      () {
        final plan = _plan(<RouteStop>[
          const RouteStop(id: 'x', label: 'x'),
          _stop('a', 30.05, 31.24),
          const RouteStop(id: 'y', label: 'y', latitude: 0, longitude: 0),
        ]);
        expect(plan.legs.map((leg) => leg.stop.id), <String>['a']);
        expect(plan.unlocated.map((stop) => stop.id), <String>['x', 'y']);
      },
    );

    test('a run with no coordinates at all is not an error', () {
      final plan = _plan(<RouteStop>[
        const RouteStop(id: 'x', label: 'x'),
        const RouteStop(id: 'y', label: 'y'),
      ]);
      expect(plan.legs, isEmpty);
      expect(plan.unlocated.length, 2);
      expect(plan.nextStop, isNull);
    });

    test('every routable stop appears exactly once', () {
      final stops = <RouteStop>[
        _stop('a', 30.05, 31.24),
        _stop('b', 30.01, 31.21),
        _stop('c', 30.09, 31.28),
        _stop('d', 30.03, 31.27),
        _stop('e', 30.07, 31.19),
      ];
      final plan = _plan(stops);
      expect(plan.legs.length, stops.length);
      expect(
        plan.legs.map((leg) => leg.stop.id).toSet(),
        stops.map((stop) => stop.id).toSet(),
      );
    });

    test('the first stop is the one nearest the captain', () {
      final plan = _plan(<RouteStop>[
        _stop('far', 30.2, 31.4),
        _stop('near', 30.021, 31.221),
        _stop('middle', 30.06, 31.26),
      ]);
      expect(plan.nextStop?.id, 'near');
    });

    test('the same input always plans the same order', () {
      final stops = <RouteStop>[
        _stop('a', 30.05, 31.24),
        _stop('b', 30.01, 31.21),
        _stop('c', 30.09, 31.28),
      ];
      final first = _plan(stops).legs.map((leg) => leg.stop.id).toList();
      final second = _plan(stops).legs.map((leg) => leg.stop.id).toList();
      expect(second, first);
    });

    test('equidistant stops are ordered by id, not by list position', () {
      // Same distance from the start, mirrored around it.
      final plan = _plan(<RouteStop>[
        _stop('b', 30.03, 31.22),
        _stop('a', 30.01, 31.22),
      ]);
      expect(plan.legs.map((leg) => leg.stop.id), <String>['a', 'b']);
    });

    test('leg distances add up to the total', () {
      final plan = _plan(<RouteStop>[
        _stop('a', 30.05, 31.24),
        _stop('b', 30.01, 31.21),
        _stop('c', 30.09, 31.28),
      ]);
      final sum = plan.legs.fold<double>(
        0,
        (total, leg) => total + leg.distanceMetres,
      );
      expect(sum, closeTo(plan.totalDistanceMetres, 0.001));
      expect(
        plan.totalDuration.inSeconds,
        plan.legs.fold<int>(0, (total, leg) => total + leg.duration.inSeconds),
      );
    });

    test('without a captain position the run starts at the first stop', () {
      final stops = <RouteStop>[
        _stop('a', 30.05, 31.24),
        _stop('b', 30.01, 31.21),
      ];
      final plan = const StopRoutePlanner().plan(stops: stops);
      expect(plan.legs.first.stop.id, 'a');
      expect(plan.legs.first.distanceMetres, 0);
    });
  });

  group('order quality', () {
    // A six-stop run where greedy alone leaves a visibly longer path; the
    // local search reaches the exhaustive optimum here.
    final knownCase = <RouteStop>[
      _stop('s0', 30.0241, 31.2436),
      _stop('s1', 30.0341, 31.2309),
      _stop('s2', 30.0541, 31.2401),
      _stop('s3', 30.0630, 31.2268),
      _stop('s4', 30.0125, 31.2184),
      _stop('s5', 30.0171, 31.2073),
    ];

    test('a known run is planned at the shortest possible length', () {
      final plan = _plan(knownCase);
      expect(plan.totalDistanceMetres, closeTo(_optimalLength(knownCase), 1));
      expect(
        plan.totalDistanceMetres,
        lessThan(_greedyLength(knownCase) - 100),
      );
    });

    test('the plan is never longer than greedy, and stays near optimal', () {
      final random = math.Random(7);
      for (var trial = 0; trial < 12; trial++) {
        final stops = <RouteStop>[
          for (var i = 0; i < 6; i++)
            _stop(
              's$i',
              30.0 + random.nextDouble() * 0.08,
              31.2 + random.nextDouble() * 0.08,
            ),
        ];
        final plan = _plan(stops);
        expect(
          plan.totalDistanceMetres,
          lessThanOrEqualTo(_greedyLength(stops) + 0.5),
          reason: 'trial $trial should not be worse than greedy',
        );
        expect(
          plan.totalDistanceMetres,
          lessThanOrEqualTo(_optimalLength(stops) * 1.15 + 1),
          reason: 'trial $trial drifted away from the shortest run',
        );
      }
    });
  });
}
