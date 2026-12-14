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

  group('orderTrackingFormatTimestamp', () {
    // What the customer must read for an instant: its local fields. The
    // stamps arrive as UTC (TIMESTAMPTZ parsed by Dart stays UTC), so a
    // formatter that reads the UTC fields directly shows Cairo a time
    // two hours behind, on the wrong date near midnight.
    String localReading(DateTime dt) {
      final local = dt.toLocal();
      final hour = local.hour.toString().padLeft(2, '0');
      final minute = local.minute.toString().padLeft(2, '0');
      return '${local.day}/${local.month}/${local.year} $hour:$minute';
    }

    test('a UTC stamp is shown in local time, not in UTC fields', () {
      // 22:30 UTC on 12/12 is 00:30 on 13/12 in Cairo (UTC+2): the
      // conversion moves both the hour and the date.
      final utc = DateTime.utc(2026, 12, 12, 22, 30);
      expect(orderTrackingFormatTimestamp(utc), localReading(utc));
      expect(
        orderTrackingFormatTimestamp(utc),
        orderTrackingFormatTimestamp(utc.toLocal()),
        reason: 'the same instant reads the same however it arrives',
      );
      if (utc.toLocal().timeZoneOffset == const Duration(hours: 2)) {
        expect(orderTrackingFormatTimestamp(utc), '13/12/2026 00:30');
      }
    });

    test('the out-for-delivery stamp reads at the local hour', () {
      final stamp = orderTrackingOutForDeliveryTimestamp(
        OrderStatus.inTransit,
        pickedUpAt,
      );
      expect(orderTrackingFormatTimestamp(stamp!), localReading(pickedUpAt));
    });
  });
}
