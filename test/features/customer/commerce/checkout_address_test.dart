import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';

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
  test('small edit keeps the pin, big edit drops it', () {
    const pinned = 'Home - 12 Nile St, Zamalek';
    expect(addressEditDropsPin(pinned, pinned), isFalse);
    expect(addressEditDropsPin(pinned, '$pinned, gate 3'), isFalse);
    expect(
      addressEditDropsPin(pinned, 'Home - 12 Nile St, Zamalek flat 5'),
      isFalse,
    );
    expect(addressEditDropsPin(pinned, '45 Tahrir Square, Downtown'), isTrue);
    expect(addressEditDropsPin(pinned, ''), isTrue);
  });
  test('order note is trimmed or null', () {
    expect(orderNoteOrNull('   '), isNull);
    expect(orderNoteOrNull(' ring twice '), 'ring twice');
  });
}
