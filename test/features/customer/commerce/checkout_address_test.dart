import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';

void main() {
  test('strips the saved-address label prefix', () {
    expect(plainDeliveryAddress('Home - 12 Nile St', 'Home'), '12 Nile St');
  });
  test('keeps text when there is no label or prefix', () {
    expect(plainDeliveryAddress('12 Nile St', ''), '12 Nile St');
    expect(
      plainDeliveryAddress('12 Nile St, flat 5', 'Home'),
      '12 Nile St, flat 5',
    );
  });
  test('keeps the edit when only the prefix remains', () {
    expect(plainDeliveryAddress('Home - ', 'Home'), 'Home -');
  });

  test('keeps the customer edit after the label prefix', () {
    expect(
      plainDeliveryAddress('Home - 12 Nile St, gate 3', 'Home'),
      '12 Nile St, gate 3',
    );
  });
  test('plain text when the label was deleted from the field', () {
    expect(plainDeliveryAddress('12 Nile St', 'Home'), '12 Nile St');
  });
  // The edit-distance rule that used to decide whether the pin survived an
  // edit is gone: a text-similarity heuristic is not evidence that a location
  // is still valid, and it dropped the pin when a customer added a floor. The
  // pin now changes only when the customer changes the point, through the
  // picker or the map, so there is no function left to test here.
  test('the pinned line reads from the pin, not the field text', () {
    final pin = UserLocation(
      latitude: 30.0,
      longitude: 31.0,
      detailedAddress: '  12 Nile St, Zamalek  ',
    );
    expect(pinnedLocationLine(pin), '12 Nile St, Zamalek');
  });
  test('order note is trimmed or null', () {
    expect(orderNoteOrNull('   '), isNull);
    expect(orderNoteOrNull(' ring twice '), 'ring twice');
  });
}
