import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BiometricCredentials {
  const BiometricCredentials({
    required this.userId,
    required this.identifier,
    required this.password,
  });

  final String userId;

  /// The LOGIN identifier (phone or username) replayed through the
  /// auth-login-identifier function - never an email. Email is not a
  /// login identifier (441); a stored email-shaped value is a legacy
  /// credential and is discarded on read.
  final String identifier;
  final String password;
}

/// The login identifier to store for biometric replay: username, then a real
/// account email (never the technical phone_<digits>@delwaqty.app one), then
/// the account's phone. users.phone only ever holds a verified number, so it
/// is a safe last resort; a typed contact number never is. Returns null when
/// the account has no usable identifier; biometric enroll must not proceed.
String? biometricLoginIdentifier({
  String? phone,
  String? username,
  String? email,
}) {
  if (username != null && username.isNotEmpty) return username;
  if (email != null &&
      email.isNotEmpty &&
      !email.toLowerCase().endsWith('@delwaqty.app')) {
    return email;
  }
  if (phone != null && phone.isNotEmpty) return phone;
  return null;
}

final biometricAuthStoreProvider = Provider<BiometricAuthStore>((ref) {
  return BiometricAuthStore(const FlutterSecureStorage());
});

class BiometricAuthStore {
  BiometricAuthStore(this._secureStorage);

  final FlutterSecureStorage _secureStorage;

  static const String _credentialKeyPrefix = 'auth_biometric_';
  static const String _activeUserKey = 'auth_biometric_active_user';
  static const String _indexKey = 'auth_biometric_index';
  static const String _labelKeyPrefix = 'auth_biometric_label_';

  Future<void> saveCredentials({
    required String userId,
    required String identifier,
    required String password,
  }) async {
    final payload = jsonEncode({
      'identifier': identifier,
      'password': password,
      'userId': userId,
    });
    await _secureStorage.write(key: _credentialKey(userId), value: payload);
    await _secureStorage.write(key: _labelKey(userId), value: identifier);
    await _secureStorage.write(key: _activeUserKey, value: userId);
    await _addToIndex(userId);
  }

  /// Login identifiers of the saved accounts (label entries only). Never
  /// reads a password entry, so the page can list accounts without
  /// touching any secret.
  Future<List<String>> savedIdentifiers() async {
    final out = <String>[];
    for (final uid in await allUserIds()) {
      final label = await _secureStorage.read(key: _labelKey(uid));
      if (label != null && label.isNotEmpty) out.add(label);
    }
    return out;
  }

  Future<BiometricCredentials?> credentialsFor(String userId) async {
    final raw = await _secureStorage.read(key: _credentialKey(userId));
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      // Current key is 'identifier'; entries written before the rename
      // carry the same value under the legacy 'email' key.
      final identifier =
          (decoded['identifier'] as String?) ?? (decoded['email'] as String?);
      final password = decoded['password'] as String?;
      if (identifier == null ||
          identifier.isEmpty ||
          password == null ||
          password.isEmpty) {
        return null;
      }
      // Only the technical phone identifier is dead; a real email is a login
      // identifier.
      if (identifier.toLowerCase().endsWith('@delwaqty.app')) {
        // Legacy credential stored when email was a login identifier
        // (registration / settings enroll saved user.email). Email
        // login is gone (441), so this entry can never sign in:
        // discard it explicitly; the user re-enrolls with their
        // phone/username on the next password login or in settings.
        await clearForUser(userId);
        return null;
      }
      return BiometricCredentials(
        userId: userId,
        identifier: identifier,
        password: password,
      );
    } catch (_) {
      return null;
    }
  }

  Future<BiometricCredentials?> credentialsForIdentifier(
    String identifier,
  ) async {
    final userIds = await allUserIds();
    for (final uid in userIds) {
      final creds = await credentialsFor(uid);
      if (creds != null &&
          creds.identifier.toLowerCase() == identifier.toLowerCase()) {
        return creds;
      }
    }
    return null;
  }

  Future<BiometricCredentials?> activeCredentials() async {
    final userId = await _secureStorage.read(key: _activeUserKey);
    if (userId == null || userId.isEmpty) return null;
    return credentialsFor(userId);
  }

  Future<String?> activeUserId() async {
    final userId = await _secureStorage.read(key: _activeUserKey);
    if (userId == null || userId.isEmpty) return null;
    return userId;
  }

  Future<bool> hasAnyCredentials() async {
    final userIds = await allUserIds();
    for (final uid in userIds) {
      final creds = await credentialsFor(uid);
      if (creds != null) return true;
    }
    return false;
  }

  Future<List<String>> allUserIds() async {
    final raw = await _secureStorage.read(key: _indexKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.whereType<String>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> clearActive() async {
    final userId = await _secureStorage.read(key: _activeUserKey);
    await _secureStorage.delete(key: _activeUserKey);
    if (userId != null && userId.isNotEmpty) {
      await _secureStorage.delete(key: _credentialKey(userId));
      await _secureStorage.delete(key: _labelKey(userId));
      await _removeFromIndex(userId);
    }
  }

  Future<void> clearForUser(String userId) async {
    final activeId = await _secureStorage.read(key: _activeUserKey);
    await _secureStorage.delete(key: _credentialKey(userId));
    await _secureStorage.delete(key: _labelKey(userId));
    await _removeFromIndex(userId);
    if (activeId == userId) {
      await _secureStorage.delete(key: _activeUserKey);
    }
  }

  Future<void> clearAll() async {
    final userIds = await allUserIds();
    for (final uid in userIds) {
      await _secureStorage.delete(key: _credentialKey(uid));
      await _secureStorage.delete(key: _labelKey(uid));
    }
    await _secureStorage.delete(key: _activeUserKey);
    await _secureStorage.delete(key: _indexKey);
  }

  Future<void> _addToIndex(String userId) async {
    final ids = await allUserIds();
    if (!ids.contains(userId)) {
      ids.add(userId);
      await _secureStorage.write(key: _indexKey, value: jsonEncode(ids));
    }
  }

  Future<void> _removeFromIndex(String userId) async {
    final ids = await allUserIds();
    ids.remove(userId);
    if (ids.isEmpty) {
      await _secureStorage.delete(key: _indexKey);
    } else {
      await _secureStorage.write(key: _indexKey, value: jsonEncode(ids));
    }
  }

  String _credentialKey(String userId) => '$_credentialKeyPrefix$userId';
  String _labelKey(String userId) => '$_labelKeyPrefix$userId';
}

const String _legacyWipeFlag = 'saved_credentials_wipe_v1';

/// One-time wipe (build 20) of passwords that older builds saved after every
/// login without asking. Runs once per install (flag in SharedPreferences),
/// then users opt in again through the save-account dialog. Never throws and
/// never logs. The flag is only set after the wipe succeeded.
Future<void> wipeLegacySavedCredentialsOnce(SharedPreferences prefs) async {
  try {
    if (prefs.getBool(_legacyWipeFlag) ?? false) return;
    await BiometricAuthStore(const FlutterSecureStorage()).clearAll();
    await prefs.remove('saved_accounts');
    await prefs.setBool(_legacyWipeFlag, true);
  } catch (_) {}
}

/// SharedPreferences key holding the first legacy identifier found at startup,
/// so the login form can prefill it once after the stored password is gone.
const String legacyPrefillSlot = 'legacy_prefill_identifier_v1';

/// Startup migration (every app): the stored-password sign-in is gone, so any
/// password still in secure storage is deleted before a lock screen can use
/// it. The first identifier is kept for the login form. Never throws.
Future<void> migrateLegacyPasswordsAtStartup(SharedPreferences prefs) async {
  try {
    final store = BiometricAuthStore(const FlutterSecureStorage());
    final ids = await store.savedIdentifiers();
    final had = ids.isNotEmpty || await store.hasAnyCredentials();
    if (!had) return;
    if (ids.isNotEmpty) await prefs.setString(legacyPrefillSlot, ids.first);
    await store.clearAll();
    await prefs.remove('saved_accounts');
    await prefs.remove('save_account_declined_v1');
  } catch (_) {}
}
