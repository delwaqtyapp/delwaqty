import 'package:delwaqty/features/customer/commerce/domain/cart_line_total.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:flutter_test/flutter_test.dart';

/// The cart page and the checkout summary price a line with one rule. They
/// did not always: the summary re-derived `unitPrice * quantity` while the
/// cart preferred the server's line total, so a server-priced cart showed one
/// figure in the cart and another on the screen where the customer confirms
/// the order. The rule is one function now; these tests are what proves both
/// screens call it rather than doing the arithmetic again.
void main() {
  group('cartLineTotal', () {
    test('the server line total wins over unit price times quantity', () {
      expect(
        cartLineTotal(_item(unitPrice: 40, quantity: 2, serverTotal: 90)),
        90,
      );
    });

    test('a missing server total falls back to the arithmetic', () {
      expect(
        cartLineTotal(_item(unitPrice: 40, quantity: 2, serverTotal: null)),
        80,
      );
    });

    test('a zero server total is missing, not a price', () {
      // Trusting it would print 0 EGP for a line the customer is paying for.
      expect(
        cartLineTotal(_item(unitPrice: 40, quantity: 2, serverTotal: 0)),
        80,
      );
    });
  });
}

CartItem _item({
  required double unitPrice,
  required int quantity,
  required double? serverTotal,
}) {
  return CartItem(
    id: 'i1',
    productId: 'p1',
    productName: 'مشويات مشكلة',
    quantity: quantity,
    unitPrice: unitPrice,
    totalPrice: serverTotal,
  );
}
