import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';

// Exhaustive predicate coverage for the order-tracking screen.
//
// clean_tester_customer_defects_test.dart already pins pickedUp/inTransit
// (driver visible), pending/delivered (hidden), and live-refresh stopping at
// delivered/cancelled. This file pins every remaining OrderStatus value so a
// future edit to either predicate cannot silently drop a stage — e.g.
// removing `ready` from orderTrackingShowsDriver would hide the captain
// exactly when the order is waiting for him.
void main() {
  group('orderTrackingShowsDriver', () {
    test('shows the captain from confirmation through transit', () {
      expect(orderTrackingShowsDriver(OrderStatus.confirmed), isTrue);
      expect(orderTrackingShowsDriver(OrderStatus.preparing), isTrue);
      expect(orderTrackingShowsDriver(OrderStatus.ready), isTrue);
      expect(orderTrackingShowsDriver(OrderStatus.pickedUp), isTrue);
      expect(orderTrackingShowsDriver(OrderStatus.inTransit), isTrue);
    });

    test('hides the captain before confirmation and after the end', () {
      expect(orderTrackingShowsDriver(OrderStatus.pending), isFalse);
      expect(orderTrackingShowsDriver(OrderStatus.delivered), isFalse);
      expect(orderTrackingShowsDriver(OrderStatus.cancelled), isFalse);
    });

    test('covers every OrderStatus value exactly once', () {
      // Guards against a new status being added without a visibility call:
      // the two groups above must partition the enum.
      const shown = {
        OrderStatus.confirmed,
        OrderStatus.preparing,
        OrderStatus.ready,
        OrderStatus.pickedUp,
        OrderStatus.inTransit,
      };
      const hidden = {
        OrderStatus.pending,
        OrderStatus.delivered,
        OrderStatus.cancelled,
      };
      expect(shown.union(hidden), OrderStatus.values.toSet());
      expect(shown.intersection(hidden), isEmpty);
      for (final status in OrderStatus.values) {
        expect(
          orderTrackingShowsDriver(status),
          shown.contains(status),
          reason: '$status visibility',
        );
      }
    });
  });

  group('orderTrackingNeedsLiveRefresh', () {
    test('polls while the order can still change', () {
      expect(orderTrackingNeedsLiveRefresh(null), isTrue);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.pending), isTrue);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.confirmed), isTrue);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.preparing), isTrue);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.ready), isTrue);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.pickedUp), isTrue);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.inTransit), isTrue);
    });

    test('stops polling at terminal states', () {
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.delivered), isFalse);
      expect(orderTrackingNeedsLiveRefresh(OrderStatus.cancelled), isFalse);
    });
  });
}
