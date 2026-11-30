import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/quick_rating_gate.dart';

Order _o(String id, OrderStatus s, DateTime at) => Order(
  id: id,
  merchantId: 'm',
  merchantName: 'M',
  subtotal: 10,
  status: s,
  createdAt: at,
  deliveredAt: at,
);

void main() {
  final now = DateTime(2026, 11, 30, 12);
  Order? pick(
    List<Order> l, {
    Set<String> rev = const {},
    Set<String> dis = const {},
  }) => pickUnratedOrder(
    l,
    reviewedOrderIds: rev,
    dismissedOrderIds: dis,
    now: now,
  );

  test('picks the newest delivered unrated order', () {
    final a = _o(
      'a',
      OrderStatus.delivered,
      now.subtract(const Duration(hours: 5)),
    );
    final b = _o(
      'b',
      OrderStatus.delivered,
      now.subtract(const Duration(hours: 1)),
    );
    expect(pick([a, b])?.id, 'b');
  });
  test('skips reviewed, dismissed, cancelled and stale orders', () {
    final r = _o(
      'r',
      OrderStatus.delivered,
      now.subtract(const Duration(hours: 1)),
    );
    final c = _o(
      'c',
      OrderStatus.cancelled,
      now.subtract(const Duration(hours: 1)),
    );
    final old = _o(
      'old',
      OrderStatus.delivered,
      now.subtract(const Duration(hours: 49)),
    );
    expect(pick([r], rev: {'r'}), isNull);
    expect(pick([r], dis: {'r'}), isNull);
    expect(pick([c]), isNull);
    expect(pick([old]), isNull);
  });
}
