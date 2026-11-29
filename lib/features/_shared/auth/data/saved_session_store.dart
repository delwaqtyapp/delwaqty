import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:biometric_signature/biometric_signature.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:characters/characters.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:delwaqty/features/_shared/auth/data/rsa_oaep.dart';

/// A saved account shown as a chip on the login screen. No secret in here.
class SavedLoginAccount {
  const SavedLoginAccount({
    required this.userId,
    required this.label,
    this.needsSignIn = false,
    this.name,
    this.google = false,
  });

  final String userId;

  /// Display name: the login identifier (username, email or phone).
  final String label;

  /// The stored token is gone or was rejected; the user types the password.
  final bool needsSignIn;

  /// Profile name for the "Welcome back" card (not a secret).
  final String? name;

  /// Created with Google: the card offers "Continue with Google" when the
  /// saved token is no longer usable.
  final bool google;

  String get displayName =>
      (name != null && name!.trim().isNotEmpty) ? name!.trim() : label;

  SavedLoginAccount copyWith({bool? needsSignIn}) => SavedLoginAccount(
    userId: userId,
    label: label,
    needsSignIn: needsSignIn ?? this.needsSignIn,
    name: name,
    google: google,
  );

  String get initial {
    final n = displayName;
    return n.isEmpty ? '?' : n.characters.first;
  }

  Map<String, dynamic> toJson() => {
    'id': userId,
    'label': label,
    'needsSignIn': needsSignIn,
    if (name != null) 'name': name,
    if (google) 'google': true,
  };

  static SavedLoginAccount? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final label = j['label'];
    if (id is! String || id.isEmpty || label is! String) return null;
    return SavedLoginAccount(
      userId: id,
      label: label,
      needsSignIn: j['needsSignIn'] == true,
      name: j['name'] is String ? j['name'] as String : null,
      google: j['google'] == true,
    );
  }
}

enum UnlockStatus { ok, canceled, needsSignIn, unavailable }

class UnlockResult {
  const UnlockResult(this.status, [this.refreshToken]);
  final UnlockStatus status;
  final String? refreshToken;
}

/// Saved customer sessions (security requirements A to C).
///
/// * Only the Supabase refresh token is kept, one copy per account, never a
///   password and never an access token.
/// * It is encrypted with the PUBLIC half of an Android Keystore RSA key, so
///   a rotated token is re-saved silently. The PRIVATE half needs the strong
///   biometric on every use and is invalidated when a fingerprint is added,
///   so reading a token always shows the fingerprint prompt.
/// * The ciphertext and the chip list sit in secure storage, separate from
///   each other. Nothing is written to SharedPreferences or the logs.
class SavedSessionStore {
  SavedSessionStore({
    FlutterSecureStorage? storage,
    BiometricSignature? biometric,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _bio = biometric ?? BiometricSignature();

  final FlutterSecureStorage _storage;
  final BiometricSignature _bio;

  static const _keyAlias = 'delwaqty_saved_sessions_v1';
  static const _indexKey = 'ss_index_v1';
  static const _pubKey = 'ss_pub_v1';
  static const _tokPrefix = 'ss_tok_v1_';
  static const _pendingPrefix = 'ss_pending_revoke_v1_';

  final Map<String, Future<void>> _locks = {};

  /// Runs [body] after any earlier operation on the same account finished.
  Future<T> _locked<T>(String userId, Future<T> Function() body) {
    final prev = _locks[userId] ?? Future<void>.value();
    final done = Completer<void>();
    _locks[userId] = done.future;
    return prev.catchError((_) {}).then((_) => body()).whenComplete(() {
      done.complete();
      if (identical(_locks[userId], done.future)) _locks.remove(userId);
    });
  }

  /// One lock for the shared chip index: every read-modify-write of the index
  /// (any account) runs one after the other, so two accounts cannot overwrite
  /// each other's change. Never held while waiting for a per-account lock.
  Future<T> _mutateIndex<T>(T Function(List<SavedLoginAccount> list) change) =>
      _locked('__index__', () async {
        final list = [...await accounts()];
        final out = change(list);
        await _writeIndex(list);
        return out;
      });

  Future<List<SavedLoginAccount>> accounts() async {
    try {
      final raw = await _storage.read(key: _indexKey);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final j in list) ?SavedLoginAccount.fromJson(j)];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeIndex(List<SavedLoginAccount> list) async {
    if (list.isEmpty) {
      await _storage.delete(key: _indexKey);
    } else {
      await _storage.write(
        key: _indexKey,
        value: jsonEncode([for (final a in list) a.toJson()]),
      );
    }
  }

  Future<bool> isSaved(String userId) async =>
      (await accounts()).any((a) => a.userId == userId);

  /// True when the phone can use the strong biometric for saved accounts.
  Future<bool> available() async {
    try {
      final a = await _bio.biometricAuthAvailable();
      return (a.canAuthenticate ?? false) && (a.hasEnrolledBiometrics ?? false);
    } catch (_) {
      return false;
    }
  }

  /// Makes sure the Keystore key exists and is still valid. Creating it shows
  /// the fingerprint prompt once, when the user taps "Save account".
  Future<RsaPublicKey?> _publicKey({
    required bool create,
    String? promptMessage,
  }) async {
    final stored = await _storage.read(key: _pubKey);
    if (stored != null) {
      final info = await _bio.getKeyInfo(
        keyAlias: _keyAlias,
        checkValidity: true,
      );
      if ((info.exists ?? false) && (info.isValid ?? false)) {
        return RsaPublicKey.fromSpki(base64.decode(stored));
      }
      await _wipeAll();
    }
    if (!create) return null;
    final res = await _bio.createKeys(
      keyAlias: _keyAlias,
      promptMessage: promptMessage,
      config: CreateKeysConfig(
        signatureType: SignatureType.rsa,
        enforceBiometric: true,
        setInvalidatedByBiometricEnrollment: true,
        useDeviceCredentials: false,
        enableDecryption: true,
        requireAuthentication: true,
      ),
    );
    final pub = res.publicKey;
    if (res.code != BiometricError.success || pub == null) return null;
    await _storage.write(key: _pubKey, value: pub);
    return RsaPublicKey.fromSpki(base64.decode(pub));
  }

  Future<void> _wipeAll() async {
    for (final a in await accounts()) {
      await _storage.delete(key: '$_tokPrefix${a.userId}');
    }
    await _storage.delete(key: _indexKey);
    await _storage.delete(key: _pubKey);
    try {
      await _bio.deleteKeys(keyAlias: _keyAlias);
    } catch (_) {}
  }

  Future<void> _writeToken(
    String userId,
    RsaPublicKey key,
    String refreshToken,
  ) async {
    final ct = rsaOaepEncrypt(
      key,
      Uint8List.fromList(utf8.encode(refreshToken)),
    );
    // One write replaces the previous ciphertext: a single copy per account.
    await _storage.write(key: '$_tokPrefix$userId', value: base64.encode(ct));
  }

  /// Saves (or replaces) an account after the user said yes. Prompts once for
  /// the fingerprint to create the key. Returns false when that fails.
  Future<bool> save({
    required String userId,
    required String label,
    required String refreshToken,
    String? promptMessage,
    String? name,
    bool google = false,
  }) => _locked(userId, () async {
    final key = await _publicKey(create: true, promptMessage: promptMessage);
    if (key == null) return false;
    await _writeToken(userId, key, refreshToken);
    await _mutateIndex(
      (list) => list
        ..removeWhere((a) => a.userId == userId)
        ..add(
          SavedLoginAccount(
            userId: userId,
            label: label,
            name: name,
            google: google,
          ),
        ),
    );
    return true;
  });

  /// Silent re-save of a rotated token. Does nothing for an unsaved account.
  Future<void> rotate(String userId, String refreshToken) =>
      _locked(userId, () async {
        try {
          if (!await isSaved(userId)) return;
          final key = await _publicKey(create: false);
          if (key == null) return;
          await _writeToken(userId, key, refreshToken);
          await _mutateIndex((list) {
            final i = list.indexWhere((a) => a.userId == userId);
            if (i >= 0 && list[i].needsSignIn) {
              list[i] = list[i].copyWith(needsSignIn: false);
            }
          });
        } catch (_) {}
      });

  Future<void> _markNeedsSignIn(String userId) async {
    await _mutateIndex((list) {
      final i = list.indexWhere((a) => a.userId == userId);
      if (i >= 0) list[i] = list[i].copyWith(needsSignIn: true);
    });
    await _storage.delete(key: '$_tokPrefix$userId');
  }

  /// Fingerprint prompt, then decrypt. The caller adopts the session and the
  /// session's own token-refresh listener calls [rotate] with the next one.
  Future<UnlockResult> unlock(
    String userId, {
    required String promptMessage,
    String? cancelText,
  }) => _locked(userId, () async {
    try {
      final ct = await _storage.read(key: '$_tokPrefix$userId');
      if (ct == null || ct.isEmpty) {
        await _markNeedsSignIn(userId);
        return const UnlockResult(UnlockStatus.needsSignIn);
      }
      final res = await _bio.decrypt(
        payload: ct,
        payloadFormat: PayloadFormat.base64,
        keyAlias: _keyAlias,
        promptMessage: promptMessage,
        config: DecryptConfig(cancelButtonText: cancelText),
      );
      switch (res.code) {
        case BiometricError.success:
          final t = res.decryptedData;
          if (t == null || t.isEmpty) {
            await _markNeedsSignIn(userId);
            return const UnlockResult(UnlockStatus.needsSignIn);
          }
          return UnlockResult(UnlockStatus.ok, t);
        case BiometricError.userCanceled:
        case BiometricError.systemCanceled:
          return const UnlockResult(UnlockStatus.canceled);
        case BiometricError.keyInvalidated:
        case BiometricError.keyNotFound:
          await _wipeAll();
          return const UnlockResult(UnlockStatus.needsSignIn);
        default:
          return const UnlockResult(UnlockStatus.unavailable);
      }
    } catch (_) {
      return const UnlockResult(UnlockStatus.unavailable);
    }
  });

  /// The server rejected the token: no retry, the account needs the password.
  Future<void> markRejected(String userId) =>
      _locked(userId, () => _markNeedsSignIn(userId));

  /// Deletes the local entry. The caller revokes on the server first.
  Future<void> remove(String userId) => _locked(userId, () async {
    await _storage.delete(key: '$_tokPrefix$userId');
    final empty = await _mutateIndex((list) {
      list.removeWhere((a) => a.userId == userId);
      return list.isEmpty;
    });
    if (empty) {
      await _storage.delete(key: _pubKey);
      try {
        await _bio.deleteKeys(keyAlias: _keyAlias);
      } catch (_) {}
    }
  });

  // Pending server revokes (removed while offline). The token sits in the
  // same Keystore-backed secure storage as the index (not biometric-bound,
  // because a revoke has to run without a prompt). It exists only for an
  // account the user already removed, and is deleted once the revoke succeeds.
  Future<void> addPendingRevoke(String userId, String refreshToken) =>
      _storage.write(key: '$_pendingPrefix$userId', value: refreshToken);

  Future<Map<String, String>> pendingRevokes() async {
    final all = await _storage.readAll();
    return {
      for (final e in all.entries)
        if (e.key.startsWith(_pendingPrefix))
          e.key.substring(_pendingPrefix.length): e.value,
    };
  }

  Future<void> clearPendingRevoke(String userId) =>
      _storage.delete(key: '$_pendingPrefix$userId');
}

final savedSessionStoreProvider = Provider<SavedSessionStore>(
  (ref) => SavedSessionStore(),
);
