import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Repeating in-app alert for new merchant orders.
///
/// Loops a chime while at least one order is still new (status
/// `pending`). It stops when no new order remains: the merchant orders
/// page syncs it with the live order list, and the push service stops
/// it when a cancellation notice arrives for the order.
/// A sound failure never throws: a silent alert beats a crash.
class NewOrderAlert {
  NewOrderAlert._();

  static const _assetPath = 'sounds/new_order_alert.wav';

  // Lazily built: constructing a real AudioPlayer talks to a platform
  // channel (GlobalAudioScope.ensureInitialized) that does not exist
  // under `flutter test`, so no real player is built at class load or
  // by debugResetForTest — only on first actual use.
  static AudioPlayer? _player;
  static final Set<String> _pendingOrderIds = {};
  static bool _playing = false;

  /// The player to use: the test fake when set, otherwise a real player
  /// built lazily on first use.
  static AudioPlayer get _playerForUse => _player ??= AudioPlayer();

  /// Test-only: replace the audio player with a fake. [debugResetForTest]
  /// drops the player so the next use builds a fresh one lazily.
  @visibleForTesting
  static set debugPlayerForTest(AudioPlayer player) {
    _player = player;
  }

  /// Test-only: clear the pending-order set and the playing flag, and
  /// drop the audio player (it is rebuilt lazily on first use, never
  /// here — building a real player would need a platform channel).
  @visibleForTesting
  static void debugResetForTest() {
    _pendingOrderIds.clear();
    _playing = false;
    _player = null;
  }

  static Future<void> start(String orderId) async {
    _pendingOrderIds.add(orderId);
    await _ensurePlaying();
  }

  static Future<void> stop(String orderId) async {
    _pendingOrderIds.remove(orderId);
    if (_pendingOrderIds.isEmpty) await _ensureStopped();
  }

  static Future<void> sync(Iterable<String> pendingOrderIds) async {
    _pendingOrderIds
      ..clear()
      ..addAll(pendingOrderIds);
    if (_pendingOrderIds.isEmpty) {
      await _ensureStopped();
    } else {
      await _ensurePlaying();
    }
  }

  static Future<void> _ensurePlaying() async {
    if (_playing) return;
    try {
      await _playerForUse.setReleaseMode(ReleaseMode.loop);
      await _playerForUse.play(AssetSource(_assetPath));
      _playing = true;
      // Race: stop() may have emptied the set while play() was in
      // flight — _ensureStopped() then returned early because _playing
      // was still false. Re-check the set now; if it is empty, the
      // alert has no order left to ring for, so stop immediately.
      if (_pendingOrderIds.isEmpty) {
        await _ensureStopped();
      }
    } catch (_) {
      _playing = false;
    }
  }

  static Future<void> _ensureStopped() async {
    if (!_playing) return;
    try {
      await _playerForUse.stop();
    } catch (_) {
      // A failed stop still clears the flag below; the re-check then
      // decides from the pending set, not from the failure.
    } finally {
      _playing = false;
    }
    // Race (mirror of the post-play re-check): start() may have added
    // an order while stop() was in flight — _ensurePlaying() then
    // returned early because _playing was still true. Re-check the
    // set now; if an order is pending, restart the loop for it.
    if (_pendingOrderIds.isNotEmpty) {
      await _ensurePlaying();
    }
  }
}
