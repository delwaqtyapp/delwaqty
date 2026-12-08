import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/pharmacy_placement.dart';

Pharmacy _pharmacy(String id, {double? lat, double? lon}) {
  return Pharmacy(id: id, name: id, latitude: lat, longitude: lon);
}

void main() {
  // Downtown Cairo; 0.009 degrees of latitude is roughly one kilometre.
  const originLat = 30.0444;
  const originLon = 31.2357;

  group('placePharmaciesByDistance', () {
    test('orders nearest first', () {
      final near = _pharmacy('near', lat: 30.0534, lon: originLon);
      final far = _pharmacy('far', lat: 30.0984, lon: originLon);
      final placed = placePharmaciesByDistance(
        pharmacies: [far, near],
        originLat: originLat,
        originLon: originLon,
        radiusKm: 15,
      );
      expect(placed.pharmacies.map((p) => p.id).toList(), ['near', 'far']);
      expect(placed.distanceKm['near']! < placed.distanceKm['far']!, isTrue);
      expect(placed.widened, isFalse);
    });

    test('leaves out pharmacies beyond the radius', () {
      final pharmacies = [
        for (var i = 0; i < 3; i++)
          _pharmacy('near$i', lat: originLat + i * 0.01, lon: originLon),
        _pharmacy('distant', lat: originLat + 0.5, lon: originLon),
      ];
      final placed = placePharmaciesByDistance(
        pharmacies: pharmacies,
        originLat: originLat,
        originLon: originLon,
        radiusKm: 5,
      );
      expect(placed.pharmacies.map((p) => p.id), isNot(contains('distant')));
    });

    test('widens to the nearest few when nothing is inside the radius', () {
      final pharmacies = [
        for (var i = 0; i < 12; i++)
          _pharmacy('far$i', lat: originLat + 0.5, lon: originLon + i * 0.001),
      ];
      final placed = placePharmaciesByDistance(
        pharmacies: pharmacies,
        originLat: originLat,
        originLon: originLon,
        radiusKm: 1,
      );
      expect(placed.pharmacies.length, 10);
      expect(placed.widened, isTrue);
    });

    test('keeps pharmacies without coordinates at the end, never dropped', () {
      final placed = placePharmaciesByDistance(
        pharmacies: [
          _pharmacy('no-pin'),
          _pharmacy('near', lat: 30.0534, lon: originLon),
        ],
        originLat: originLat,
        originLon: originLon,
        radiusKm: 15,
      );
      expect(placed.pharmacies.map((p) => p.id).toList(), ['near', 'no-pin']);
      expect(placed.distanceKm.containsKey('no-pin'), isFalse);
    });

    test('keeps the server order when the customer has no position', () {
      final placed = placePharmaciesByDistance(
        pharmacies: [
          _pharmacy('a', lat: 30.5, lon: originLon),
          _pharmacy('b', lat: 30.0444, lon: originLon),
        ],
        originLat: null,
        originLon: null,
        radiusKm: 15,
      );
      expect(placed.pharmacies.map((p) => p.id).toList(), ['a', 'b']);
      expect(placed.distanceKm, isEmpty);
    });
  });
}
