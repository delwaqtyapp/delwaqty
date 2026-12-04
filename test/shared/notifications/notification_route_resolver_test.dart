import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/domain/entities/app_notification.dart';
import 'package:delwaqty/shared/notifications/notification_route_resolver.dart';

void main() {
  group('NotificationRouteResolver', () {
    test('resolve returns the deep link when allowed', () {
      expect(NotificationRouteResolver.resolve(deepLink: '/orders'), '/orders');
      // 722 (R4-07): the order chat deep link passes through unchanged.
      expect(
        NotificationRouteResolver.resolve(
          deepLink: '/orders/order-1/chat/room-2',
        ),
        '/orders/order-1/chat/room-2',
      );
      // 722 fix: the decline link is the /market tracking route, which
      // exists as GoRoute 'orders/:orderId/tracking' under '/market'
      // (CommerceModule) — a pass-through assertion alone proves no route.
      expect(
        NotificationRouteResolver.resolve(
          deepLink: '/market/orders/order-1/tracking',
        ),
        '/market/orders/order-1/tracking',
      );
      expect(
        NotificationRouteResolver.resolve(
          deepLink: '/orders/order-1/chat/room-2',
          context: AppContext.admin,
        ),
        isNull,
      );
      expect(
        NotificationRouteResolver.resolve(
          deepLink: '/admin/complaints',
          context: AppContext.admin,
        ),
        '/admin/complaints',
      );
    });

    test('resolve returns null when disallowed or empty', () {
      expect(NotificationRouteResolver.resolve(), isNull);
      expect(NotificationRouteResolver.resolve(deepLink: ''), isNull);
      expect(
        NotificationRouteResolver.resolve(deepLink: '/javascript:alert(1)'),
        isNull,
      );
      expect(
        NotificationRouteResolver.resolve(deepLink: '/admin/complaints'),
        isNull,
      );
    });

    test('safe falls back to /notifications', () {
      expect(NotificationRouteResolver.safe(), '/notifications');
      expect(
        NotificationRouteResolver.safe(deepLink: '/javascript:alert(1)'),
        '/notifications',
      );
      expect(
        NotificationRouteResolver.safe(deepLink: '/admin/complaints'),
        '/notifications',
      );
    });

    test('safePayload resolves from the payload and falls back', () {
      const payload = NotificationPayload(deepLink: '/wallet');
      expect(NotificationRouteResolver.safePayload(payload), '/wallet');

      const empty = NotificationPayload();
      expect(NotificationRouteResolver.safePayload(empty), '/notifications');
    });
  });
}
