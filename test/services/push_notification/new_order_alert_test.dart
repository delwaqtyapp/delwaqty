import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:delwaqty/services/push_notification/new_order_alert.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A fake player that holds [play] in flight until the test releases
/// it, so the start/stop race can be reproduced deterministically.
class _FakeAudioPlayer extends AudioPlayer {
  final _playStarted = Completer<void>();
  final _playGate = Completer<void>();
  final _stopStarted = Completer<void>();
  final _stopGate = Completer<void>();
  int playCallCount = 0;
  int stopCallCount = 0;

  /// When true, [stop] is held in flight until [releaseStop].
  bool holdStop = false;

  /// Completes when [play] has been entered (and is now held).
  Future<void> get playStarted => _playStarted.future;

  /// Lets the held [play] complete. Idempotent.
  void releasePlay() {
    if (!_playGate.isCompleted) _playGate.complete();
  }

  /// Completes when [stop] has been entered (and is now held).
  Future<void> get stopStarted => _stopStarted.future;

  /// Lets the held [stop] complete. Idempotent.
  void releaseStop() {
    if (!_stopGate.isCompleted) _stopGate.complete();
  }

  @override
  Future<void> setReleaseMode(ReleaseMode releaseMode) async {}

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    playCallCount++;
    if (!_playStarted.isCompleted) _playStarted.complete();
    await _playGate.future;
  }

  @override
  Future<void> stop() async {
    stopCallCount++;
    if (!_stopStarted.isCompleted) _stopStarted.complete();
    if (holdStop) await _stopGate.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The fake extends AudioPlayer, whose constructor runs _create(),
  // which calls the platform channels (global `init`, then `create`).
  // No platform exists under `flutter test`, so mock both method
  // channels to answer null. Mocking only the global channel is not
  // enough: _create() would then fail on `create`. The fake overrides
  // play/stop/setReleaseMode, so no real audio call ever happens.
  setUpAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'),
      (MethodCall call) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (MethodCall call) async => null,
    );
  });

  late _FakeAudioPlayer fake;

  setUp(() {
    NewOrderAlert.debugResetForTest();
    fake = _FakeAudioPlayer();
    NewOrderAlert.debugPlayerForTest = fake;
  });

  tearDown(() {
    // Release a held play()/stop() so a failed test cannot hang the
    // next one.
    fake.releasePlay();
    fake.releaseStop();
    NewOrderAlert.debugResetForTest();
  });

  group('NewOrderAlert', () {
    test('start plays, stop with no orders left stops', () async {
      final started = NewOrderAlert.start('order-1');
      await fake.playStarted;
      fake.releasePlay();
      await started;

      expect(fake.playCallCount, 1);
      expect(fake.stopCallCount, 0);

      await NewOrderAlert.stop('order-1');
      expect(fake.stopCallCount, 1);
    });

    test('stop while play is in flight leaves the sound off', () async {
      final started = NewOrderAlert.start('order-1');
      await fake.playStarted;
      // stop() runs while play() is still in flight: the set empties
      // before _playing is true, so _ensureStopped() returns early.
      await NewOrderAlert.stop('order-1');
      // Now let play() finish: without the re-check after play, the
      // alert would end up playing with an empty set.
      fake.releasePlay();
      await started;

      expect(fake.playCallCount, 1);
      // The fix: the re-check after play sees an empty set and stops.
      expect(fake.stopCallCount, 1);
    });

    test('start while stop is in flight restarts the sound', () async {
      final started = NewOrderAlert.start('order-1');
      await fake.playStarted;
      fake.releasePlay();
      await started;
      expect(fake.playCallCount, 1);

      // stop() is held in flight while a new order arrives: start()
      // adds it, but _ensurePlaying() returns early because _playing
      // is still true.
      fake.holdStop = true;
      final stopping = NewOrderAlert.stop('order-1');
      await fake.stopStarted;
      await NewOrderAlert.start('order-2');
      expect(fake.playCallCount, 1);

      // Now let stop() finish: without the re-check after stop, the
      // alert would end up silent with order-2 still pending.
      fake.releaseStop();
      await stopping;

      // The fix: the re-check after stop sees order-2 and restarts.
      expect(fake.stopCallCount, 1);
      expect(fake.playCallCount, 2);
    });

    test('sync with pending orders plays; sync empty stops', () async {
      final synced = NewOrderAlert.sync(['order-1', 'order-2']);
      await fake.playStarted;
      fake.releasePlay();
      await synced;

      expect(fake.playCallCount, 1);
      expect(fake.stopCallCount, 0);

      await NewOrderAlert.sync(<String>[]);
      expect(fake.stopCallCount, 1);
    });

    test('a second order while playing does not replay', () async {
      final first = NewOrderAlert.start('order-1');
      await fake.playStarted;
      fake.releasePlay();
      await first;

      await NewOrderAlert.start('order-2');
      expect(fake.playCallCount, 1);

      // Stopping one order leaves the other ringing.
      await NewOrderAlert.stop('order-1');
      expect(fake.stopCallCount, 0);

      await NewOrderAlert.stop('order-2');
      expect(fake.stopCallCount, 1);
    });
  });
}
