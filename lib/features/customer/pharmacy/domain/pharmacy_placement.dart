import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';

/// The pharmacy directory placed around the customer.
///
/// Same rules the rest of discovery uses ([placeByDistance]): inside the
/// platform radius nearest first, widened to the nearest few when nothing is
/// close, and places with no coordinates kept at the end rather than dropped.
/// It is a separate function only because a [Pharmacy] is not a
/// `DiscoveryEntry`; the distances and the maths come from the shared helpers.
class PharmacyPlacement {
  const PharmacyPlacement({
    required this.pharmacies,
    required this.distanceKm,
    required this.widened,
  });

  /// Nothing is known about the customer's position: the list is unchanged
  /// and carries no distances.
  const PharmacyPlacement.unplaced(this.pharmacies)
    : distanceKm = const {},
      widened = false;

  final List<Pharmacy> pharmacies;

  /// Distance in kilometres per pharmacy id, for every pharmacy with
  /// coordinates (including the ones the radius hid, so a caller can still
  /// label them).
  final Map<String, double> distanceKm;

  /// True when fewer than [kMinInsideRadius] pharmacies were inside the
  /// radius, so the nearest [kWidenedCount] are shown instead.
  final bool widened;
}

PharmacyPlacement placePharmaciesByDistance({
  required List<Pharmacy> pharmacies,
  required double? originLat,
  required double? originLon,
  required double radiusKm,
}) {
  if (!hasCoordinates(originLat, originLon)) {
    return PharmacyPlacement.unplaced(pharmacies);
  }
  final located = <(Pharmacy, double)>[];
  final unlocated = <Pharmacy>[];
  for (final pharmacy in pharmacies) {
    if (hasCoordinates(pharmacy.latitude, pharmacy.longitude)) {
      located.add((
        pharmacy,
        haversineKm(
          originLat!,
          originLon!,
          pharmacy.latitude!,
          pharmacy.longitude!,
        ),
      ));
    } else {
      unlocated.add(pharmacy);
    }
  }
  // List.sort is not stable: break ties by the order the server sent.
  final index = <Pharmacy, int>{
    for (var i = 0; i < pharmacies.length; i++) pharmacies[i]: i,
  };
  located.sort((a, b) {
    final byDistance = a.$2.compareTo(b.$2);
    return byDistance != 0 ? byDistance : index[a.$1]!.compareTo(index[b.$1]!);
  });
  final inside = located.where((row) => row.$2 <= radiusKm).toList();
  final widened = inside.length < kMinInsideRadius;
  final shown = widened ? located.take(kWidenedCount).toList() : inside;
  return PharmacyPlacement(
    pharmacies: [for (final row in shown) row.$1, ...unlocated],
    distanceKm: {for (final row in located) row.$1.id: row.$2},
    widened: widened && shown.any((row) => row.$2 > radiusKm),
  );
}
