import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// 604: the pickup OTP must never reach a client payload again, the legacy
// driver direct-table writes must stay deleted, and service bookings /
// reservations must be created through their RPCs only.
// Modelled on offer_read_path_581_test.dart: these are source-level guards,
// because the leak is a read path, not a value a unit test can observe.
void main() {
  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  String read(String path) => File(path).readAsStringSync();

  test('no pickupOtp field or pickup_otp column reference remains in lib/', () {
    final offenders = <String>[];
    for (final file in libFiles) {
      final src = file.readAsStringSync();
      if (src.contains('pickupOtp')) {
        offenders.add('${file.path}: pickupOtp');
      }
      // Quoted: a real column reference in a select / row map. Unquoted
      // mentions inside 604 comments are documentation, not reads.
      if (src.contains("'pickup_otp'")) {
        offenders.add("${file.path}: 'pickup_otp'");
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('no star-select on rides remains in lib/', () {
    final starSelect = RegExp(r"\.from\('rides'\)\s*\.select\(\s*\)");
    final offenders = <String>[];
    for (final file in libFiles) {
      final src = file.readAsStringSync();
      if (starSelect.hasMatch(src)) {
        offenders.add(file.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'star-select on rides in: ${offenders.join(', ')}',
    );
  });

  test(
    'watchActiveDelivery does not stream the full rides row to the driver',
    () {
      final src = read(
        'lib/features/customer/delivery/data/datasources/remote/'
        'supabase_delivery_data_source.dart',
      );
      final start = src.indexOf('Stream<DeliveryOrder?> watchActiveDelivery');
      final end = src.indexOf(
        'Future<DeliveryOrder?> getActiveDelivery',
        start,
      );
      expect(start, greaterThan(-1));
      expect(end, greaterThan(start));
      final body = src.substring(start, end);
      expect(body.contains('.stream('), isFalse);
      expect(body.contains('getActiveDelivery('), isTrue);
    },
  );

  test('legacy driver direct-table writes stay deleted', () {
    const driverFiles = [
      'lib/features/driver/data/datasources/remote/supabase_driver_data_source.dart',
      'lib/features/driver/data/repositories/driver_repository_impl.dart',
      'lib/features/driver/domain/repositories/driver_repository.dart',
    ];
    for (final path in driverFiles) {
      final src = read(path);
      expect(
        src.contains('Future<void> acceptDelivery('),
        isFalse,
        reason: '$path still declares acceptDelivery',
      );
      expect(
        src.contains('Future<void> rejectDelivery('),
        isFalse,
        reason: '$path still declares rejectDelivery',
      );
      expect(
        src.contains('Future<void> updateDeliveryStatus('),
        isFalse,
        reason: '$path still declares updateDeliveryStatus',
      );
    }
  });

  test('bookings and reservations are created through their RPCs only', () {
    final bookingSrc = read(
      'lib/features/customer/home_services/data/repositories/'
      'service_booking_repository_impl.dart',
    );
    expect(bookingSrc.contains(".from('service_bookings').insert("), isFalse);
    expect(bookingSrc.contains("'create_service_booking'"), isTrue);

    final reservationSrc = read(
      'lib/features/customer/restaurant/data/datasources/remote/'
      'supabase_reservation_data_source.dart',
    );
    expect(reservationSrc.contains(".from('reservations').insert("), isFalse);
    expect(reservationSrc.contains("'create_reservation'"), isTrue);
  });
}
