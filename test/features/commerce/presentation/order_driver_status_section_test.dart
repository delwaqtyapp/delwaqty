import 'dart:async';

import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('assets/fonts/Cairo-400.ttf'))).load();
  });

  Order orderWith(OrderStatus status) => Order(
    id: 'order-1',
    merchantId: 'merchant-1',
    merchantName: 'متجر',
    subtotal: 50,
    status: status,
    createdAt: DateTime(2026),
  );

  OrderDeliveryRide rideWithDriver() => const OrderDeliveryRide(
    id: 'ride-1',
    driverId: 'driver-1',
    driverName: 'كابتن أحمد',
    status: 'matched',
  );

  // The card fades in (AnimatedFadeIn: 300ms delay + 600ms fade). CI showed
  // pumpAndSettle leaving that timer pending at teardown in the null-emission
  // tests, so advance fake time past the animation explicitly instead.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump();
  }

  Future<void> pumpSection(
    WidgetTester tester,
    Order order,
    StreamController<OrderDeliveryRide?> controller,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          orderDeliveryRideProvider.overrideWith(
            (ref, orderId) => controller.stream,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: ThemeData(fontFamily: 'Cairo'),
          home: Scaffold(
            body: SingleChildScrollView(
              child: OrderDriverStatusSection(order: order),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets(
    'R4-03: in-transit order without a streamed ride never says the driver is yet to be assigned',
    (tester) async {
      final controller = StreamController<OrderDeliveryRide?>.broadcast();
      addTearDown(controller.close);

      await pumpSection(tester, orderWith(OrderStatus.inTransit), controller);
      controller.add(null);
      await settle(tester);

      expect(find.text('السائق في الطريق إليك'), findsOneWidget);
      expect(find.text('سيتم تعيين السائق قريباً'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'R4-03: in-transit order with an assigned driver shows the driver by name',
    (tester) async {
      final controller = StreamController<OrderDeliveryRide?>.broadcast();
      addTearDown(controller.close);

      await pumpSection(tester, orderWith(OrderStatus.inTransit), controller);
      controller.add(rideWithDriver());
      await settle(tester);

      expect(find.text('السائق في الطريق إليك'), findsOneWidget);
      expect(find.text('كابتن أحمد'), findsOneWidget);
      expect(find.text('سيتم تعيين السائق قريباً'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'R4-03: confirmed order without a driver still says assignment is pending',
    (tester) async {
      final controller = StreamController<OrderDeliveryRide?>.broadcast();
      addTearDown(controller.close);

      await pumpSection(tester, orderWith(OrderStatus.confirmed), controller);
      controller.add(null);
      await settle(tester);

      expect(find.text('سيتم تعيين السائق قريباً'), findsOneWidget);
      expect(find.text('السائق في الطريق إليك'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'R4-03: preparing order with an assigned driver shows the driver as assigned',
    (tester) async {
      final controller = StreamController<OrderDeliveryRide?>.broadcast();
      addTearDown(controller.close);

      await pumpSection(tester, orderWith(OrderStatus.preparing), controller);
      controller.add(rideWithDriver());
      await settle(tester);

      expect(find.text('تم تعيين السائق'), findsOneWidget);
      expect(find.text('كابتن أحمد'), findsOneWidget);
      expect(find.text('سيتم تعيين السائق قريباً'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
