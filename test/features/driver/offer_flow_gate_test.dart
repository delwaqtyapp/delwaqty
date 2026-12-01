import 'dart:async';

import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_hub_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OfferFlowGate', () {
    test('a second run is skipped while the first is in flight', () async {
      final gate = OfferFlowGate();
      final blocker = Completer<void>();
      var firstRan = 0;
      var secondRan = 0;

      final first = gate.run(() async {
        firstRan++;
        await blocker.future;
      });
      // Let the first run start before attempting the second.
      await Future<void>.delayed(Duration.zero);
      expect(gate.isBusy, isTrue);

      final second = gate.run(() async {
        secondRan++;
      });
      expect(await second, isNull);
      expect(secondRan, 0);

      blocker.complete();
      await first;
      expect(firstRan, 1);
      expect(gate.isBusy, isFalse);
    });

    test('the gate releases after completion and after an error', () async {
      final gate = OfferFlowGate();
      expect(await gate.run(() async => 1), 1);
      expect(gate.isBusy, isFalse);

      await expectLater(
        gate.run<int>(() async => throw StateError('boom')),
        throwsStateError,
      );
      expect(gate.isBusy, isFalse);

      // Still usable afterwards.
      expect(await gate.run(() async => 2), 2);
    });
  });
}
