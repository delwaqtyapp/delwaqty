import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the idempotency key of an unfinished top-up request on the device, so
/// a retry after an app kill, leaving the page or a lost response sends the same
/// key and the server returns the first request instead of creating a second.
/// Stores only a hash of the amount and reference, never the values.
class TopupKeyStore {
  TopupKeyStore(this._prefs, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final SharedPreferences _prefs;
  final DateTime Function() _now;
  static const _maxAge = Duration(hours: 24);

  String _k(String scope) => 'topup_key_$scope';

  static String fingerprint(num amount, String? reference) =>
      '${amount.toStringAsFixed(2)}|${(reference ?? '').trim()}'.hashCode
          .toRadixString(36);

  /// The stored key for this exact amount and reference, or a new one that is
  /// stored before the request is sent.
  Future<String> keyFor(String scope, num amount, String? reference) async {
    final fp = fingerprint(amount, reference);
    final raw = _prefs.getString(_k(scope));
    if (raw != null) {
      final parts = raw.split('|');
      if (parts.length == 3 && parts[0] == fp) {
        final at = DateTime.fromMillisecondsSinceEpoch(
          int.tryParse(parts[1]) ?? 0,
        );
        if (_now().difference(at) < _maxAge) return parts[2];
      }
    }
    final ms = _now().millisecondsSinceEpoch;
    final key =
        'tk-${ms.toRadixString(36)}-${Random().nextInt(1 << 32).toRadixString(36)}';
    await _prefs.setString(_k(scope), '$fp|$ms|$key');
    return key;
  }

  Future<void> clear(String scope) => _prefs.remove(_k(scope));
}
