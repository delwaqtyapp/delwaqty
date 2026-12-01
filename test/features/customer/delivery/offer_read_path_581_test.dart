import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// 581: an offered driver cannot read the rides base row. The offer stream
// must go through get_delivery_offer_ride and never select from rides.
void main() {
  final src = File(
    'lib/features/customer/delivery/data/datasources/remote/'
    'supabase_delivery_data_source.dart',
  ).readAsStringSync();

  String body(String start, String end) {
    final a = src.indexOf(start);
    final b = src.indexOf(end, a);
    expect(a, greaterThan(-1), reason: '$start not found');
    expect(b, greaterThan(a), reason: '$end not found');
    return src.substring(a, b);
  }

  test('watchDeliveryOffers does not read the rides table', () {
    final watch = body(
      'Stream<List<RideOffer>> watchDeliveryOffers',
      '_fetchOfferRide(String rideId)',
    );
    expect(watch.contains(".from('rides')"), isFalse);
    expect(watch.contains('_fetchOfferRide('), isTrue);
  });

  test('the offer fetch is the 581 RPC', () {
    final fetch = body('_fetchOfferRide(String rideId)', '// ── Lifecycle');
    expect(fetch.contains("'get_delivery_offer_ride'"), isTrue);
    expect(fetch.contains("'p_ride_id'"), isTrue);
    // The base-row read exists only as the pre-581 rollout fallback: after the
    // RPC call and inside the PGRST202 / 42883 (function missing) branch.
    final rpcAt = fetch.indexOf("'get_delivery_offer_ride'");
    final ridesAt = fetch.indexOf(".from('rides')");
    final guardAt = fetch.indexOf("e.code != 'PGRST202'");
    expect(ridesAt, greaterThan(rpcAt));
    expect(guardAt, greaterThan(rpcAt));
    expect(ridesAt, greaterThan(guardAt));
    expect(fetch.contains("'42883'"), isTrue);
  });
}
