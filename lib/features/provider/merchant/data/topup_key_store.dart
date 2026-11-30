import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Raised when the key cannot be read or saved. The request must not be sent:
/// without a stored key a retry could create a second top-up.
class TopupKeyStoreException implements Exception {
  const TopupKeyStoreException();
}

/// Keeps the idempotency key of an unfinished top-up request on the device, so
/// a retry after an app kill, leaving the page or a lost response sends the same
/// key and the server returns the first request instead of creating a second.
/// Stores only a SHA-256 of the amount and reference, never the values. Keys
/// are scoped by signed-in user and shop, and kept (not erased) on sign-out so
/// an uncertain request stays recoverable for the same user; they expire after
/// 24 hours. One slot per user and shop: a changed amount or reference
/// overwrites the stored key, so only the most recent unfinished request is
/// recoverable. This is not full deduplication.
class TopupKeyStore {
  TopupKeyStore(this._prefs, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final SharedPreferences _prefs;
  final DateTime Function() _now;
  static const _maxAge = Duration(hours: 24);

  static String _k(String userId, String merchantId) =>
      'topup_key_${sha256.convert(utf8.encode('$userId|$merchantId')).toString().substring(0, 24)}';

  /// Stable across processes and devices: SHA-256 over an unambiguous encoding
  /// (version, amount to 2 decimals, UTF-8 byte length of the reference, the
  /// reference).
  static String fingerprint(num amount, String? reference) {
    final ref = (reference ?? '').trim();
    final canonical =
        'v1|${amount.toStringAsFixed(2)}|${utf8.encode(ref).length}|$ref';
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  /// The stored key for this exact amount and reference, or a new one that is
  /// saved before the request is sent. Throws [TopupKeyStoreException] when the
  /// identity is missing or storage fails.
  Future<String> keyFor(
    String? userId,
    String? merchantId,
    num amount,
    String? reference,
  ) async {
    if (userId == null ||
        userId.isEmpty ||
        merchantId == null ||
        merchantId.isEmpty) {
      throw const TopupKeyStoreException();
    }
    final fp = fingerprint(amount, reference);
    final slot = _k(userId, merchantId);
    try {
      final raw = _prefs.getString(slot);
      if (raw != null) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        final at = DateTime.fromMillisecondsSinceEpoch(m['t'] as int);
        if (m['f'] == fp && _now().difference(at) < _maxAge) {
          return m['k'] as String;
        }
      }
      final ms = _now().millisecondsSinceEpoch;
      final key =
          'tk-${ms.toRadixString(36)}-${Random.secure().nextInt(1 << 32).toRadixString(36)}';
      final ok = await _prefs.setString(
        slot,
        jsonEncode({'f': fp, 't': ms, 'k': key}),
      );
      if (!ok) throw const TopupKeyStoreException();
      return key;
    } on TopupKeyStoreException {
      rethrow;
    } catch (_) {
      throw const TopupKeyStoreException();
    }
  }

  /// Forget the key after the server accepted the request.
  Future<void> clear(String? userId, String? merchantId) async {
    if (userId == null || merchantId == null) return;
    await _prefs.remove(_k(userId, merchantId));
  }
}
