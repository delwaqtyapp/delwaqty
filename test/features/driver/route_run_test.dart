import 'dart:async';

import 'package:delwaqty/features/customer/delivery/data/datasources/remote/supabase_delivery_data_source.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guards the two ways the captain's route screen used to go quiet, plus the
/// consent rule for the customer's phone number.
///
/// The screen itself needs a live captain and a live run; what is checked here
/// is the polling loop and the contact merge, which are where the screen's
/// honesty actually lives.
DeliveryOrder stop(
  String id, {
  String? phone,
  String? name,
  String status = 'matched',
}) => DeliveryOrder(
  id: id,
  serviceType: 'food_delivery',
  pickupLatitude: 30.0,
  pickupLongitude: 31.0,
  dropoffLatitude: 30.1,
  dropoffLongitude: 31.1,
  status: status,
  recipientPhone: phone,
  recipientName: name,
);

void main() {
  group('the route poll', () {
    test(
      'speaks on the first read even when the captain carries nothing',
      () async {
        // The old sentinel started at '' - the same signature an empty run
        // produces - so a captain with no stops waited on a stream that never
        // spoke and sat on the spinner.
        var reads = 0;
        final events = <List<DeliveryOrder>>[];
        final sub = SupabaseDeliveryDataSource.watchRun(() async {
          reads++;
          return const <DeliveryOrder>[];
        }, interval: const Duration(milliseconds: 20)).listen(events.add);

        await Future<void>.delayed(const Duration(milliseconds: 10));
        await sub.cancel();

        expect(reads, 1);
        expect(events, hasLength(1));
        expect(events.single, isEmpty);
      },
    );

    test('reports a read failure and keeps retrying', () async {
      var reads = 0;
      final errors = <Object>[];
      final runs = <List<DeliveryOrder>>[];
      final sub = SupabaseDeliveryDataSource.watchRun(
        () async {
          reads++;
          if (reads == 1) throw StateError('network down');
          return [stop('ride-1')];
        },
        interval: const Duration(milliseconds: 20),
      ).listen(runs.add, onError: errors.add);

      await Future<void>.delayed(const Duration(milliseconds: 60));
      await sub.cancel();

      // The failure reached the screen instead of being swallowed...
      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
      // ...and the loop was still running afterwards, so the run came back.
      expect(reads, greaterThan(1));
      expect(runs, hasLength(1));
      expect(runs.single.single.id, 'ride-1');
    });

    test('does not re-emit an unchanged run', () async {
      var reads = 0;
      final runs = <List<DeliveryOrder>>[];
      final sub = SupabaseDeliveryDataSource.watchRun(() async {
        reads++;
        return [stop('ride-1')];
      }, interval: const Duration(milliseconds: 20)).listen(runs.add);

      await Future<void>.delayed(const Duration(milliseconds: 70));
      await sub.cancel();

      expect(reads, greaterThan(1));
      expect(runs, hasLength(1));
    });
  });

  group('the customer contact on a stop', () {
    test('an order takes the phone the contact RPC returns', () {
      final merged = SupabaseDeliveryDataSource.mergeContact(stop('ride-1'), {
        'order_id': 'ride-1',
        'phone': '+201000000001',
        'full_name': 'Mona',
      }, orderRow: true);
      expect(merged.recipientPhone, '+201000000001');
      expect(merged.recipientName, 'Mona');
    });

    test('an order loses the phone when the customer withdraws consent', () {
      // The RPC stops returning the row once consent is gone. The stop must
      // stop showing the number it showed a moment ago, not fall back to it.
      final cached = stop('ride-1', phone: '+201000000001', name: 'Mona');
      final merged = SupabaseDeliveryDataSource.mergeContact(
        cached,
        null,
        orderRow: true,
      );
      expect(merged.recipientPhone, isNull);
      expect(merged.recipientName, isNull);
    });

    test('an order treats a blank phone as no phone', () {
      final merged = SupabaseDeliveryDataSource.mergeContact(
        stop('ride-1', phone: '+201000000001'),
        {'order_id': 'ride-1', 'phone': '   '},
        orderRow: true,
      );
      expect(merged.recipientPhone, isNull);
    });

    test('a ride keeps its own recipient phone when the RPC has none', () {
      // Ride rows carry recipient_* on the deliveries view; the order RPC is
      // not the source there and must not erase it.
      final ride = stop('ride-1', phone: '+201000000002');
      expect(
        SupabaseDeliveryDataSource.mergeContact(
          ride,
          null,
          orderRow: false,
        ).recipientPhone,
        '+201000000002',
      );
      expect(
        SupabaseDeliveryDataSource.mergeContact(ride, {
          'phone': null,
        }, orderRow: false).recipientPhone,
        '+201000000002',
      );
    });
  });
}
