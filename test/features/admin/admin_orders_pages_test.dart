import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/admin/orders/domain/entities/admin_order.dart';
import 'package:delwaqty/features/admin/orders/presentation/admin_orders_providers.dart';
import 'package:delwaqty/features/admin/orders/presentation/pages/admin_order_detail_page.dart';
import 'package:delwaqty/features/admin/orders/presentation/pages/admin_orders_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _wrap(Widget child, List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: child,
    ),
  );
}

AdminOrderPage _pageWithOneOrder() {
  return AdminOrderPage.fromJson(<String, dynamic>{
    'total': 1,
    'limit': 50,
    'offset': 0,
    'rows': <dynamic>[
      <String, dynamic>{
        'id': 'order-1',
        'status': 'preparing',
        'created_at': '2026-12-05T10:00:00Z',
        'total_amount': 110.5,
        'merchant_name': 'Shop One',
        'payment_status': 'pending',
        'ride_id': 'ride-1',
        'ride_status': 'arrived',
      },
    ],
  });
}

AdminOrderDetail _detail() {
  return AdminOrderDetail.fromJson(<String, dynamic>{
    'order': <String, dynamic>{
      'id': 'order-1',
      'status': 'ready',
      'payment_status': 'pending',
      'total_amount': 110.5,
      'delivery_address': '1 Test Street',
      'merchant_name': 'Shop One',
    },
    'ride': <String, dynamic>{
      'id': 'ride-1',
      'status': 'arrived',
      'driver_name': 'Captain One',
    },
    'offers': <dynamic>[
      <String, dynamic>{
        'offer_id': 'offer-1',
        'driver_id': 'driver-1',
        'captain_name': 'Captain One',
        'status': 'accepted',
      },
    ],
    'audit': <dynamic>[
      <String, dynamic>{'action': 'ORDER_REASSIGN', 'reason': 'captain tired'},
    ],
  });
}

void main() {
  testWidgets('the list renders an order', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(const AdminOrdersPage(), <Override>[
        adminOrdersProvider.overrideWith(
          (Ref ref) async => _pageWithOneOrder(),
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shop One'), findsOneWidget);
    expect(find.textContaining('110.50'), findsOneWidget);
    expect(find.textContaining('Preparing'), findsWidgets);
  });

  testWidgets('an empty list says so instead of rendering nothing', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const AdminOrdersPage(), <Override>[
        adminOrdersProvider.overrideWith(
          (Ref ref) async => AdminOrderPage.fromJson(<String, dynamic>{
            'total': 0,
            'rows': <dynamic>[],
          }),
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('No orders match'), findsOneWidget);
  });

  testWidgets(
    'a failed fetch shows the failure and a retry, not a blank page',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(const AdminOrdersPage(), <Override>[
          adminOrdersProvider.overrideWith(
            (Ref ref) async => throw Exception('rpc failed'),
          ),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not load orders'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    },
  );

  testWidgets('the detail page renders the ride, offers, audit and actions', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const AdminOrderDetailPage(orderId: 'order-1'), <Override>[
        adminOrderDetailProvider('order-1')
            .overrideWith((Ref ref) async => _detail()),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('Captain One'), findsWidgets);
    expect(find.text('ORDER_REASSIGN'), findsOneWidget);

    // The actions sit below the fold, and an action an admin cannot reach is
    // the same as a missing action, so the test scrolls to them.
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(find.textContaining('Force-cancel'), findsOneWidget);
    expect(find.textContaining('Reassign'), findsOneWidget);
  });

  testWidgets('a missing order says so instead of an empty screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const AdminOrderDetailPage(orderId: 'missing'), <Override>[
        adminOrderDetailProvider('missing')
            .overrideWith((Ref ref) async => null),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('not found'), findsOneWidget);
  });
}
