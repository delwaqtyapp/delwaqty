import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/pharmacy_phone.dart';

void main() {
  group('dialablePharmacyNumber', () {
    test('keeps an Egyptian mobile in international form', () {
      expect(dialablePharmacyNumber('01001234567'), '+201001234567');
    });

    test('accepts the ways a mobile gets typed', () {
      expect(dialablePharmacyNumber('0100 123 4567'), '+201001234567');
      expect(dialablePharmacyNumber('0100-123-4567'), '+201001234567');
      expect(dialablePharmacyNumber(' 01001234567 '), '+201001234567');
    });

    test('accepts the 00 international prefix', () {
      expect(dialablePharmacyNumber('00201001234567'), '+201001234567');
    });

    test('accepts a number already in international form', () {
      expect(dialablePharmacyNumber('+20 100 123 4567'), '+201001234567');
      expect(dialablePharmacyNumber('201001234567'), '+201001234567');
    });

    test('accepts a mobile typed without the leading zero', () {
      expect(dialablePharmacyNumber('1001234567'), '+201001234567');
    });

    test('accepts a Cairo landline', () {
      expect(dialablePharmacyNumber('0223456789'), '+20223456789');
      expect(dialablePharmacyNumber('02 2345 6789'), '+20223456789');
    });

    test('refuses a number that cannot dial', () {
      // Short codes and truncated mobiles are not pharmacy numbers; the card
      // must show "no number" instead of a call button that does nothing.
      expect(dialablePharmacyNumber('12345'), isNull);
      expect(dialablePharmacyNumber('0100123456'), isNull);
      expect(dialablePharmacyNumber('010012345678'), isNull);
    });

    test('refuses text that is not a number', () {
      expect(dialablePharmacyNumber('مش متوفر'), isNull);
      expect(dialablePharmacyNumber('ask at the counter'), isNull);
      expect(dialablePharmacyNumber('   '), isNull);
      expect(dialablePharmacyNumber(''), isNull);
      expect(dialablePharmacyNumber(null), isNull);
    });
  });
}
