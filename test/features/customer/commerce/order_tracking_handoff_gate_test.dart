import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';

void main() {
  group('orderTrackingShowsHandoffAndPhoneShare', () {
    test('shows once the captain has the order: pickedUp and inTransit', () {
      expect(
        orderTrackingShowsHandoffAndPhoneShare(OrderStatus.pickedUp),
        isTrue,
      );
      expect(
        orderTrackingShowsHandoffAndPhoneShare(OrderStatus.inTransit),
        isTrue,
      );
    });

    test('stays hidden before pickup and after the order ends', () {
      for (final status in [
        OrderStatus.pending,
        OrderStatus.confirmed,
        OrderStatus.preparing,
        OrderStatus.ready,
        OrderStatus.delivered,
        OrderStatus.cancelled,
      ]) {
        expect(
          orderTrackingShowsHandoffAndPhoneShare(status),
          isFalse,
          reason: '$status must not show the dropoff code / phone share',
        );
      }
    });
  });
}
