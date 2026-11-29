import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/config/supabase_config.dart';

/// True when [e] means the auth server refused the saved refresh token: a 400
/// or 401 response, or adopt() finding no session. Network errors, timeouts
/// and 5xx answers are not rejections, so the saved token is kept.
bool isSavedTokenRejection(Object e) {
  if (e is! AuthException || e is AuthRetryableFetchException) return false;
  if (e.message == 'session_rejected') return true;
  const rejected = {400, 401};
  return rejected.contains(int.tryParse(e.statusCode ?? ''));
}

/// Session calls used by saved accounts and "Set a password". Tokens never go
/// to a log or an exception message.
class SavedSessionService {
  SavedSessionService([this._injected]);
  final SupabaseClient? _injected;
  SupabaseClient get _client => _injected ?? Supabase.instance.client;

  /// Profile name from the auth metadata (not a secret).
  String? get currentName {
    final m = _client.auth.currentUser?.userMetadata;
    for (final k in ['full_name', 'name', 'display_name']) {
      final v = m?[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  bool get currentIsGoogle => (_client.auth.currentUser?.identities ?? const [])
      .any((i) => i.provider == 'google');

  String? get currentUserId => _client.auth.currentUser?.id;
  String? get currentRefreshToken => _client.auth.currentSession?.refreshToken;

  /// Signs in with a saved refresh token. Throws when the server rejects it.
  Future<void> adopt(String refreshToken) async {
    final res = await _client.auth.setSession(refreshToken);
    if (res.session == null) {
      throw const AuthException('session_rejected');
    }
  }

  /// Revokes the session behind [refreshToken] on the server (refresh for an
  /// access token, then logout). True when the server confirmed it, or the
  /// token was already dead (400/401).
  Future<bool> revokeRemote(String refreshToken) async {
    try {
      final base = SupabaseConfig.url;
      final headers = {
        'apikey': SupabaseConfig.anonKey,
        'Content-Type': 'application/json',
      };
      final r = await http
          .post(
            Uri.parse('$base/auth/v1/token?grant_type=refresh_token'),
            headers: headers,
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 12));
      if (r.statusCode == 400 || r.statusCode == 401) return true;
      if (r.statusCode != 200) return false;
      final access = (jsonDecode(r.body) as Map)['access_token'] as String?;
      if (access == null) return false;
      final out = await http
          .post(
            Uri.parse('$base/auth/v1/logout?scope=global'),
            headers: {...headers, 'Authorization': 'Bearer $access'},
          )
          .timeout(const Duration(seconds: 12));
      return out.statusCode == 204 || out.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Ends every session of the signed-in account on every device.
  Future<void> signOutEverywhere() =>
      _client.auth.signOut(scope: SignOutScope.global);

  /// Google/Facebook accounts have no password until the user sets one.
  bool get needsPassword {
    final u = _client.auth.currentUser;
    if (u == null) return false;
    if (u.userMetadata?['password_set'] == true) return false;
    final providers = <String>{
      for (final p in (u.appMetadata['providers'] as List? ?? const []))
        p.toString(),
      if (u.appMetadata['provider'] != null)
        u.appMetadata['provider'].toString(),
    };
    return providers.isNotEmpty &&
        !providers.contains('email') &&
        !providers.contains('phone');
  }

  /// Sets the password, then ends all OTHER sessions of the account.
  Future<void> setPassword(String password) async {
    await _client.auth.updateUser(
      UserAttributes(password: password, data: {'password_set': true}),
    );
    await _client.auth.signOut(scope: SignOutScope.others);
    try {
      await _client.rpc('notify_password_added');
    } catch (_) {}
  }
}

final savedSessionServiceProvider = Provider<SavedSessionService>(
  (ref) => SavedSessionService(),
);
