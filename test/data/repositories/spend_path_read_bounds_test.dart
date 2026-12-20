import 'dart:async';

import 'package:delwaqty/core/errors/exceptions.dart' as app_errors;
import 'package:delwaqty/data/datasources/remote/supabase_coupon_data_source.dart';
import 'package:delwaqty/data/datasources/remote/supabase_favorite_data_source.dart';
import 'package:delwaqty/data/repositories/coupon_repository_impl.dart';
import 'package:delwaqty/data/repositories/favorite_repository_impl.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/coupon.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/restaurant/data/datasources/remote/supabase_delivery_zone_data_source.dart';
import 'package:delwaqty/features/customer/restaurant/data/datasources/remote/supabase_modifier_data_source.dart';
import 'package:delwaqty/features/customer/restaurant/data/datasources/remote/supabase_order_tracking_data_source.dart';
import 'package:delwaqty/features/customer/restaurant/data/datasources/remote/supabase_reservation_data_source.dart';
import 'package:delwaqty/features/customer/restaurant/data/repositories/delivery_zone_repository_impl.dart';
import 'package:delwaqty/features/customer/restaurant/data/repositories/modifier_repository_impl.dart';
import 'package:delwaqty/features/customer/restaurant/data/repositories/order_tracking_repository_impl.dart';
import 'package:delwaqty/features/customer/restaurant/data/repositories/reservation_repository_impl.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/order_tracking.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/product_modifier.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/reservation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// The reads where a stalled connection is a customer trying to spend money and
// nothing happening - the product page's options, the checkout's coupons and
// delivery zones, order tracking - plus the two list screens that had no way to
// retry until this patch. Each lands on a screen that already shows a failure
// the customer can act on, so the bound only has to make the wait finite.

void main() {
  testWidgets('a stalled modifier read fails at the customer bound', (
    tester,
  ) async {
    final dataSource = _Modifiers();
    when(() => dataSource.getModifiers(any()))
        .thenAnswer((_) => Completer<List<ProductModifier>>().future);
    await _expectTimeoutAtTheBound(
      tester,
      () => ModifierRepositoryImpl(dataSource).getModifiers('p1'),
    );
  });

  testWidgets('a stalled coupon read fails at the customer bound', (
    tester,
  ) async {
    final dataSource = _Coupons();
    when(() => dataSource.validateCoupon(any(), any()))
        .thenAnswer((_) => Completer<Coupon?>().future);
    await _expectTimeoutAtTheBound(
      tester,
      () => CouponRepositoryImpl(dataSource).validateCoupon('SAVE10', 100),
    );
  });

  testWidgets('a stalled delivery-zone read fails at the customer bound', (
    tester,
  ) async {
    final dataSource = _Zones();
    when(() => dataSource.getZones(any()))
        .thenAnswer((_) => Completer<List<DeliveryZone>>().future);
    await _expectTimeoutAtTheBound(
      tester,
      () => DeliveryZoneRepositoryImpl(dataSource).getZones('m1'),
    );
  });

  testWidgets('a stalled tracking read fails at the customer bound', (
    tester,
  ) async {
    final dataSource = _Tracking();
    when(() => dataSource.getTracking(any()))
        .thenAnswer((_) => Completer<List<OrderTracking>>().future);
    await _expectTimeoutAtTheBound(
      tester,
      () => OrderTrackingRepositoryImpl(dataSource).getTracking('o1'),
    );
  });

  testWidgets('a stalled favourites read fails at the customer bound', (
    tester,
  ) async {
    final dataSource = _Favorites();
    when(() => dataSource.getFavorites())
        .thenAnswer((_) => Completer<List<Favorite>>().future);
    await _expectTimeoutAtTheBound(
      tester,
      () => FavoriteRepositoryImpl(dataSource).getFavorites(),
    );
  });

  testWidgets('a stalled reservations read fails at the customer bound', (
    tester,
  ) async {
    final dataSource = _Reservations();
    when(() => dataSource.getUserReservations(any()))
        .thenAnswer((_) => Completer<List<Reservation>>().future);
    await _expectTimeoutAtTheBound(
      tester,
      () => ReservationRepositoryImpl(dataSource).getUserReservations('u1'),
    );
  });
}

Future<void> _expectTimeoutAtTheBound(
  WidgetTester tester,
  Future<Object?> Function() read,
) async {
  Object? error;
  read().then<void>((_) {}, onError: (Object e) => error = e);

  // 19 s: a slow connection is never turned into an error.
  await tester.pump(const Duration(seconds: 19));
  expect(error, isNull, reason: 'a slow read must not read as a broken one');

  await tester.pump(const Duration(seconds: 2));
  expect(
    error,
    isA<app_errors.TimeoutException>(),
    reason: 'the bound is the shared constant, and it lands as the app timeout',
  );
}

class _Modifiers extends Mock implements SupabaseModifierDataSource {}

class _Coupons extends Mock implements SupabaseCouponDataSource {}

class _Zones extends Mock implements SupabaseDeliveryZoneDataSource {}

class _Tracking extends Mock implements SupabaseOrderTrackingDataSource {}

class _Favorites extends Mock implements SupabaseFavoriteDataSource {}

class _Reservations extends Mock implements SupabaseReservationDataSource {}
