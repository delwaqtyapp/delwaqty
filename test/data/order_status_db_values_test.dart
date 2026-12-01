import 'package:delwaqty/data/datasources/remote/supabase_order_data_source.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cancel_order_button.dart';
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

  group('parseOrderStatus', () {
    test('maps the DB vocabulary onto the enum', () {
      expect(parseOrderStatus('pending'), OrderStatus.pending);
      expect(parseOrderStatus('confirmed'), OrderStatus.confirmed);
      expect(parseOrderStatus('preparing'), OrderStatus.preparing);
      expect(parseOrderStatus('ready'), OrderStatus.ready);
      expect(parseOrderStatus('delivering'), OrderStatus.inTransit);
      expect(parseOrderStatus('picked_up'), OrderStatus.pickedUp);
      expect(parseOrderStatus('in_transit'), OrderStatus.inTransit);
      expect(parseOrderStatus('delivered'), OrderStatus.delivered);
      expect(parseOrderStatus('cancelled'), OrderStatus.cancelled);
    });

    test('fails closed: an unknown status is not pending/cancellable', () {
      for (final unknown in ['out_for_delivery', 'refunded', '', 'PENDING']) {
        final parsed = parseOrderStatus(unknown);
        expect(parsed, OrderStatus.preparing, reason: unknown);
        expect(canCustomerCancel(parsed), isFalse, reason: unknown);
      }
    });
  });
}
