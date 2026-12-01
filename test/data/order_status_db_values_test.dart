import 'package:delwaqty/data/datasources/remote/supabase_order_data_source.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('orderStatusDbValues', () {
    test('inTransit filters on the DB value delivering', () {
      expect(orderStatusDbValues(OrderStatus.inTransit), ['delivering']);
    });

    test('pickedUp filters on the DB value picked_up', () {
      expect(orderStatusDbValues(OrderStatus.pickedUp), ['picked_up']);
    });

    test('other statuses keep their name', () {
      for (final s in [
        OrderStatus.pending,
        OrderStatus.confirmed,
        OrderStatus.preparing,
        OrderStatus.ready,
        OrderStatus.delivered,
        OrderStatus.cancelled,
      ]) {
        expect(orderStatusDbValues(s), [s.name], reason: s.name);
      }
    });
  });
}
