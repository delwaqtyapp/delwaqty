import 'dart:convert';

import 'package:delwaqty/features/admin/location_tracking/data/datasources/remote/supabase_location_data_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockHttpClient extends Mock implements http.Client {}

void main() {
  setUpAll(() {
    registerFallbackValue(http.Request('GET', Uri.parse('https://x')));
  });

  late _MockHttpClient httpClient;
  late SupabaseClient supabase;
  late SupabaseLocationDataSource dataSource;
  late Map<String, String> canned;
  late List<String> requestedPaths;

  const driverId = 'd1111111-1111-4111-8111-111111111111';
  const userId = 'u2222222-2222-4222-8222-222222222222';
  const locationRow =
      '{"driver_id":"$driverId","latitude":30.0444,"longitude":31.2357,'
      '"heading":90.0,"speed":12.5,"ride_id":null,'
      '"updated_at":"2026-12-04T06:36:00+00:00"}';

  setUp(() {
    httpClient = _MockHttpClient();
    supabase = SupabaseClient(
      'https://example.supabase.co',
      'anon-key',
      httpClient: httpClient,
    );
    dataSource = SupabaseLocationDataSource(supabase);
    canned = {};
    requestedPaths = [];
    when(() => httpClient.send(any())).thenAnswer((invocation) async {
      final request = invocation.positionalArguments[0] as http.Request;
      requestedPaths.add(request.url.path);
      final body = canned.entries
          .firstWhere(
            (e) => request.url.path.contains(e.key),
            orElse: () => const MapEntry('', '[]'),
          )
          .value;
      return http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        200,
        request: request,
      );
    });
  });

  test('getActiveDrivers reads driver_locations, not location_updates',
      () async {
    canned = {
      'driver_locations': '[$locationRow]',
      'drivers': '[{"id":"$driverId","user_id":"$userId"}]',
    };

    final drivers = await dataSource.getActiveDrivers();

    expect(
      requestedPaths.any((p) => p.contains('driver_locations')),
      isTrue,
      reason: 'the live map must read the live positions table',
    );
    expect(
      requestedPaths.any((p) => p.contains('location_updates')),
      isFalse,
      reason: 'location_updates is empty (0 rows) and nothing writes it',
    );
    expect(drivers, hasLength(1));
    expect(drivers.first.userId, userId);
    expect(drivers.first.latitude, 30.0444);
    expect(drivers.first.longitude, 31.2357);
    expect(drivers.first.heading, 90.0);
    expect(drivers.first.speed, 12.5);
    expect(drivers.first.isMoving, isTrue);
    expect(
      drivers.first.recordedAt,
      DateTime.parse('2026-12-04T06:36:00+00:00'),
    );
  });

  test('getActiveDrivers skips a position whose driver has no user', () async {
    canned = {
      'driver_locations':
          '[$locationRow,{"driver_id":"d9999999-9999-4999-8999-999999999999",'
              '"latitude":30.0,"longitude":31.0,"heading":null,"speed":null,'
              '"ride_id":null,"updated_at":"2026-12-04T06:30:00+00:00"}]',
      'drivers': '[{"id":"$driverId","user_id":"$userId"}]',
    };

    final drivers = await dataSource.getActiveDrivers();

    expect(drivers, hasLength(1));
    expect(drivers.first.userId, userId);
  });

  test('getLatestLocation resolves the driver, then its position', () async {
    canned = {
      'drivers': '[{"id":"$driverId"}]',
      'driver_locations': '[$locationRow]',
    };

    final latest = await dataSource.getLatestLocation(userId);

    expect(latest, isNotNull);
    expect(latest!.userId, userId);
    expect(latest.latitude, 30.0444);
    expect(latest.isMoving, isTrue);
    expect(
      requestedPaths.first,
      contains('drivers'),
      reason: 'the user id must resolve to a driver id first',
    );
  });

  test('getLatestLocation returns null when the user is not a driver',
      () async {
    canned = {'drivers': '[]', 'driver_locations': '[$locationRow]'};

    expect(await dataSource.getLatestLocation(userId), isNull);
    expect(
      requestedPaths.any((p) => p.contains('driver_locations')),
      isFalse,
      reason: 'no driver row means no position lookup',
    );
  });
}
