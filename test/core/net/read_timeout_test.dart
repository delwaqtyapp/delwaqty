import 'dart:async';

import 'package:delwaqty/core/errors/exceptions.dart' as app_errors;
import 'package:delwaqty/core/net/read_timeout.dart';
import 'package:flutter_test/flutter_test.dart';

/// The customer path used to have no bound on a read at all: a connection
/// that stalled rather than failed left the screen in `waiting` forever, so
/// the customer saw a spinner with nothing to press (19 Dec founder report).
/// These tests pin the two halves of the fix - the read fails, and it fails
/// as the type the UI already renders as "the request took too long".
void main() {
  test('a read that never answers fails as the app timeout', () async {
    final stalled = Completer<int>().future;
    await expectLater(
      stalled.withCustomerReadTimeout(limit: const Duration(milliseconds: 10)),
      throwsA(isA<app_errors.TimeoutException>()),
    );
  });

  test(
    'a read that answers inside the limit is passed through untouched',
    () async {
      final value = await Future<int>.value(7)
          .withCustomerReadTimeout(limit: const Duration(seconds: 5));
      expect(value, 7);
    },
  );

  test('the customer-path limit is one constant, and it is 20 seconds', () {
    // One number for every surface on the path: two values would make the
    // same stall look slow on one screen and broken on another.
    expect(kCustomerReadTimeout, const Duration(seconds: 20));
  });
}
