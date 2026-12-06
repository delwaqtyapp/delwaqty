import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/delivery/data/datasources/remote/delivery_trip_tracking_source.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/order_live_map_section.dart';
import 'package:delwaqty/features/customer/ride/domain/entities/ride.dart';

void main() {
  test('map shows only with a driver and a live trip', () {
    expect(shouldShowLiveMap(RideStatus.matched, hasDriver: true), isTrue);
    expect(shouldShowLiveMap(RideStatus.inTrip, hasDriver: true), isTrue);
    expect(shouldShowLiveMap(RideStatus.searching, hasDriver: false), isFalse);
    expect(shouldShowLiveMap(RideStatus.completed, hasDriver: true), isFalse);
    expect(shouldShowLiveMap(RideStatus.cancelled, hasDriver: true), isFalse);
  });

  Ride ride(RideStatus st, {String driverId = 'd', String? driverPhone}) =>
      Ride(
        id: 'r1',
        riderId: 'u',
        driverId: driverId,
        driverName: 'Ahmed',
        driverPhone: driverPhone,
        pickupLatitude: 30,
        pickupLongitude: 31,
        pickupAddress: 'a',
        dropoffLatitude: 30.1,
        dropoffLongitude: 31.1,
        dropoffAddress: 'b',
        status: st,
        estimatedMinutes: 12,
        createdAt: DateTime(2026),
      );

  Future<void> pump(
    WidgetTester tester, {
    OrderDeliveryRide? linked,
    Ride? r,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          orderDeliveryRideProvider.overrideWith(
            (ref, id) => Stream.value(linked),
          ),
          deliveryTripStreamProvider.overrideWith(
            (ref, id) => r == null ? const Stream.empty() : Stream.value(r),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: OrderLiveMapSection(orderId: 'o1')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('hidden without a linked ride or driver', (tester) async {
    await pump(tester);
    expect(find.byType(Card), findsNothing);
    await pump(
      tester,
      linked: const OrderDeliveryRide(id: 'r1', status: 'searching'),
    );
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('hidden once the trip is finished', (tester) async {
    await pump(
      tester,
      linked: const OrderDeliveryRide(
        id: 'r1',
        status: 'completed',
        driverId: 'd',
      ),
      r: ride(RideStatus.completed),
    );
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('shows the driver card with a localized ETA', (tester) async {
    await pump(
      tester,
      linked: const OrderDeliveryRide(
        id: 'r1',
        status: 'inTrip',
        driverId: 'd',
      ),
      r: ride(RideStatus.inTrip),
    );
    expect(find.byType(Card), findsOneWidget);
    expect(find.textContaining('≈12'), findsOneWidget);
    expect(find.textContaining('~'), findsNothing);
  });

  testWidgets('hidden when the lookup and the trip disagree on the driver', (
    tester,
  ) async {
    // Reassignment: the lookup already reports the new captain while the
    // trip poll still holds the previous one. The section must withhold
    // the captain — showing the card would let the customer call the
    // WRONG person.
    await pump(
      tester,
      linked: const OrderDeliveryRide(
        id: 'r1',
        status: 'inTrip',
        driverId: 'd-new',
      ),
      r: ride(RideStatus.inTrip, driverId: 'd'),
    );
    expect(find.byType(Card), findsNothing);
    expect(find.textContaining('Ahmed'), findsNothing);
  });

  testWidgets('hidden when the lookup has no driver even if a trip exists', (
    tester,
  ) async {
    // The lookup reports no driver at all: the section stays hidden even
    // though the trip stream carries a captain.
    await pump(
      tester,
      linked: const OrderDeliveryRide(id: 'r1', status: 'searching'),
      r: ride(RideStatus.inTrip, driverId: 'd'),
    );
    expect(find.byType(Card), findsNothing);
    expect(find.textContaining('Ahmed'), findsNothing);
  });

  testWidgets('shows the driver card when the lookup and the trip agree', (
    tester,
  ) async {
    await pump(
      tester,
      linked: const OrderDeliveryRide(
        id: 'r1',
        status: 'inTrip',
        driverId: 'd',
      ),
      r: ride(RideStatus.inTrip, driverId: 'd', driverPhone: '01000000000'),
    );
    expect(find.byType(Card), findsOneWidget);
    expect(find.textContaining('Ahmed'), findsOneWidget);
    expect(find.byIcon(Icons.phone_rounded), findsOneWidget);
  });
}
