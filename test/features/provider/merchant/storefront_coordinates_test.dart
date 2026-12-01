import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_storefront_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a 0,0 row means no coordinates, so the picker opens with null', () {
    final (lat, lng) = normalizedStorefrontCoordinates(0, 0);
    expect(lat, isNull);
    expect(lng, isNull);
  });

  test('missing coordinates stay missing', () {
    for (final (a, b) in [(null, 31.0), (30.0, null), (null, null)]) {
      final (lat, lng) = normalizedStorefrontCoordinates(a, b);
      expect(lat, isNull);
      expect(lng, isNull);
    }
  });

  test('real coordinates pass through', () {
    final (lat, lng) = normalizedStorefrontCoordinates(30.044, 31.235);
    expect(lat, 30.044);
    expect(lng, 31.235);
    // 0 latitude with a real longitude is a valid point, not "missing".
    final (lat2, lng2) = normalizedStorefrontCoordinates(0, 31.235);
    expect(lat2, 0);
    expect(lng2, 31.235);
  });
}
