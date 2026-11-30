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
}
