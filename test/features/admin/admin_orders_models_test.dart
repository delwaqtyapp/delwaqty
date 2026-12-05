import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/orders/domain/entities/admin_order.dart';
import 'package:delwaqty/features/admin/orders/presentation/admin_orders_providers.dart';

void main() {
  group('AdminOrderPage.fromJson', () {
    test('reads rows, total and paging', () {
      final page = AdminOrderPage.fromJson(<String, dynamic>{
        'ok': true,
        'total': 120,
        'limit': 50,
        'offset': 50,
        'rows': <dynamic>[
          <String, dynamic>{
            'id': 'order-1',
            'status': 'preparing',
            'created_at': '2026-12-05T10:00:00Z',
            'total_amount': 110.5,
            'merchant_name': 'Shop',
            'ride_id': 'ride-1',
            'ride_status': 'arrived',
          },
        ],
      });

      expect(page.total, 120);
      expect(page.offset, 50);
      expect(page.rows, hasLength(1));
      expect(page.rows.first.id, 'order-1');
      expect(page.rows.first.totalAmount, 110.5);
      expect(page.rows.first.hasDelivery, isTrue);
      expect(page.hasMore, isTrue);
    });

    test('a numeric sent as a string still parses', () {
      final page = AdminOrderPage.fromJson(<String, dynamic>{
        'total': 1,
        'rows': <dynamic>[
          <String, dynamic>{
            'id': 'order-2',
            'status': 'pending',
            'total_amount': '95.25',
          },
        ],
      });

      expect(page.rows.first.totalAmount, 95.25);
      expect(page.rows.first.hasDelivery, isFalse);
      expect(page.hasMore, isFalse);
    });

    test('an empty page is not an error', () {
      final page = AdminOrderPage.fromJson(<String, dynamic>{
        'total': 0,
        'rows': <dynamic>[],
      });
      expect(page.rows, isEmpty);
      expect(page.hasMore, isFalse);
    });
  });

  group('AdminOrderDetail.fromJson', () {
    test('carries the ride, the offers with captain names and the audit', () {
      final detail = AdminOrderDetail.fromJson(<String, dynamic>{
        'ok': true,
        'order': <String, dynamic>{'id': 'order-3', 'status': 'ready'},
        'ride': <String, dynamic>{
          'id': 'ride-3',
          'status': 'arrived',
          'driver_name': 'Captain One',
        },
        'offers': <dynamic>[
          <String, dynamic>{
            'offer_id': 'offer-1',
            'driver_id': 'driver-1',
            'captain_name': 'Captain One',
            'status': 'accepted',
            'eta_minutes': 12,
          },
        ],
        'audit': <dynamic>[
          <String, dynamic>{
            'action': 'ORDER_REASSIGN',
            'created_at': '2026-12-05T10:30:00Z',
            'reason': 'captain tired',
            'after': <String, dynamic>{'driver_id': 'driver-2'},
          },
        ],
      });

      expect(detail.id, 'order-3');
      expect(detail.rideId, 'ride-3');
      expect(detail.rideDriverName, 'Captain One');
      expect(detail.offers.single.captainName, 'Captain One');
      expect(detail.offers.single.etaMinutes, 12);
      expect(detail.audit.single.action, 'ORDER_REASSIGN');
      expect(detail.audit.single.after?['driver_id'], 'driver-2');
    });
  });

  group('AdminOrderFilters', () {
    test('a status filter resets paging', () {
      const filters = AdminOrderFilters(offset: 100);
      final next = filters.copyWith(status: 'preparing', offset: 0);
      expect(next.status, 'preparing');
      expect(next.offset, 0);
    });

    test('clearing the status keeps the rest', () {
      const filters = AdminOrderFilters(status: 'ready', search: 'cairo');
      final next = filters.copyWith(clearStatus: true);
      expect(next.status, isNull);
      expect(next.search, 'cairo');
    });
  });
}
