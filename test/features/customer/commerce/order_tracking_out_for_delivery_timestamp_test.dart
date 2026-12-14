import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';

void main() {
  final pickedUpAt = DateTime.utc(2026, 12, 12, 5, 30);

  group('orderTrackingOutForDeliveryTimestamp', () {
    test('stamps the step from the ride start once the captain has it', () {
      for (final status in [
        OrderStatus.pickedUp,
        OrderStatus.inTransit,
        OrderStatus.delivered,
      ]) {
        expect(
          orderTrackingOutForDeliveryTimestamp(status, pickedUpAt),
          pickedUpAt,
          reason: '$status happened at the ride start',
        );
      }
    });

    test('no stamp before pickup, even if a ride row carries a start', () {
      for (final status in [
        OrderStatus.pending,
        OrderStatus.confirmed,
        OrderStatus.preparing,
        OrderStatus.ready,
        OrderStatus.cancelled,
      ]) {
        expect(
          orderTrackingOutForDeliveryTimestamp(status, pickedUpAt),
          isNull,
          reason: '$status has not gone out for delivery',
        );
      }
    });

    test('no linked ride yet means no invented time', () {
      expect(
        orderTrackingOutForDeliveryTimestamp(OrderStatus.inTransit, null),
        isNull,
      );
    });
  });
}
