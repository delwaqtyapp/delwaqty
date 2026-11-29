import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Turns an inbound `io.delwaqty://login-callback...` link into a session
/// ONLY when it carries a PKCE `code` (or is an error link, which creates no
/// session).
///
/// The Supabase SDK's own deep-link observer is switched off
/// (`detectSessionInUri: false`) because gotrue accepts a fragment
/// `#access_token=...&refresh_token=...` even in PKCE mode: any app or page
/// could fire such a link with the attacker's own tokens and sign this
/// device into the attacker's account (login fixation). A PKCE `code` is
/// bound to the code verifier stored on this device, so a foreign code cannot
/// be exchanged.
class AuthLinkGuard {
  AuthLinkGuard._();

  static const Duration _recent = Duration(seconds: 20);

  static final StreamController<String> _exchanged =
      StreamController<String>.broadcast();
  static String? _lastUserId;
  static DateTime? _lastAt;
  static StreamSubscription<Uri?>? _sub;

  /// True for a PKCE `code` link or an error link; false for everything else
  /// (fragment/query access tokens, token_hash, bare links).
  static bool isExchangeable(Uri uri) {
    final q = uri.queryParameters;
    if (q.containsKey('code')) return true;
    Map<String, String> frag = const {};
    try {
      if (uri.fragment.contains('=')) frag = Uri.splitQueryString(uri.fragment);
    } catch (_) {}
    bool err(Map<String, String> m) =>
        m.containsKey('error') ||
        m.containsKey('error_code') ||
        m.containsKey('error_description');
    return err(q) || err(frag);
  }

  /// Completes with the user id of a PKCE exchange that just succeeded, or
  /// null on timeout. Returns immediately when one finished moments ago.
  static Future<String?> waitForExchange({
    Duration timeout = const Duration(seconds: 7),
    DateTime Function() now = DateTime.now,
  }) async {
    final at = _lastAt;
    if (at != null && now().difference(at) < _recent) return _lastUserId;
    try {
      return await _exchanged.stream.first.timeout(timeout);
    } on TimeoutException {
      return null;
    }
  }

  static bool hasRecentExchange({DateTime Function() now = DateTime.now}) {
    final at = _lastAt;
    return at != null && now().difference(at) < _recent;
  }

  static void record(String userId, {DateTime? at}) {
    _lastUserId = userId;
    _lastAt = at ?? DateTime.now();
    if (!_exchanged.isClosed) _exchanged.add(userId);
  }

  static void resetForTest() {
    _lastUserId = null;
    _lastAt = null;
  }

  /// Exchanges [uri] when it is exchangeable. Never throws.
  static Future<void> handle(
    GoTrueClient auth,
    Uri uri, {
    Future<AuthSessionUrlResponse> Function(Uri)? exchange,
  }) async {
    if (!isExchangeable(uri)) return;
    try {
      final res = await (exchange ?? auth.getSessionFromUrl)(uri);
      record(res.session.user.id);
    } catch (_) {
      // Expired, foreign or error links: no session, the resolver shows the
      // matching dialog.
    }
  }

  /// Handles the launch link (awaited, so a cold start from a recovery link
  /// is exchanged before the app reads the session) and then listens.
  static Future<void> start(
    GoTrueClient auth, {
    Future<Uri?> Function()? initialLink,
    Stream<Uri?>? links,
  }) async {
    if (_sub != null) return;
    final appLinks = (initialLink == null || links == null) ? AppLinks() : null;
    _sub = (links ?? appLinks!.uriLinkStream).listen((uri) {
      if (uri != null) unawaited(handle(auth, uri));
    }, onError: (Object _) {});
    try {
      final uri = await (initialLink ?? appLinks!.getInitialLink)();
      if (uri != null) await handle(auth, uri);
    } catch (_) {}
  }
}
