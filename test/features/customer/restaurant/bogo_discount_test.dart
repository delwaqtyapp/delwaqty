import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:flutter_test/flutter_test.dart';

// Area A finding 16: BOGO is the cheapest eligible unit free — not a
// fraction of the whole order total.
Offer _bogoOffer({
  List<String> productIds = const ['p-1', 'p-2'],
  double? cap,
}) => Offer(
  id: 'o-1',
  merchantId: 'm-1',
  title: 'BOGO',
  discountType: 'bogo',
  discountValue: 0,
  maximumDiscount: cap,
  productIds: productIds,
  createdAt: DateTime.utc(2026, 12, 2),
);

void main() {
  test('cheapest eligible unit is free', () {
    final discount = calculateBogoDiscount(_bogoOffer(), [
      (productId: 'p-1', unitPrice: 100.0, quantity: 1),
      (productId: 'p-2', unitPrice: 40.0, quantity: 1),
      (productId: 'p-9', unitPrice: 1000.0, quantity: 1),
    ]);
    expect(discount, 40.0);
  });

  test('quantity expands to units: cheapest of all units wins', () {
    final discount = calculateBogoDiscount(_bogoOffer(), [
      (productId: 'p-1', unitPrice: 30.0, quantity: 2),
      (productId: 'p-2', unitPrice: 50.0, quantity: 1),
    ]);
    expect(discount, 30.0);
  });

  test('a single eligible unit gets no discount', () {
    final discount = calculateBogoDiscount(_bogoOffer(), [
      (productId: 'p-1', unitPrice: 100.0, quantity: 1),
    ]);
    expect(discount, 0.0);
  });

  test('cap is respected', () {
    final discount = calculateBogoDiscount(_bogoOffer(cap: 25), [
      (productId: 'p-1', unitPrice: 100.0, quantity: 2),
    ]);
    expect(discount, 25.0);
  });

  test('no matching product discounts nothing', () {
    final discount = calculateBogoDiscount(_bogoOffer(), [
      (productId: 'p-9', unitPrice: 100.0, quantity: 2),
    ]);
    expect(discount, 0.0);
  });
}
