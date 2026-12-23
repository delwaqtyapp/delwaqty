import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';

/// What one cart line costs the customer, in EGP.
///
/// The server-provided line total wins when it is present, because it is what
/// the order will be charged for; the arithmetic is the fallback for a cart
/// the server has not priced. A zero total is missing rather than a price -
/// treating it as a value would print "0 EGP" for a line the customer is
/// paying for.
///
/// This exists as one function because it used to be two copies of the same
/// rule: the cart page carried it with this reasoning and the checkout
/// summary re-derived the line total as `unitPrice * quantity`. Two copies
/// of a pricing rule drift, and the drift lands on the figure a customer
/// reads immediately before he confirms. The cart page's comment records
/// that they once disagreed; this is the fix that stops it recurring.
double cartLineTotal(CartItem item) {
  final serverTotal = item.totalPrice;
  if (serverTotal == null || serverTotal == 0) {
    return item.unitPrice * item.quantity;
  }
  return serverTotal;
}
