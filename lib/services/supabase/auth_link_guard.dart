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

  static final StreamController<({String userId, String path})> _exchanged =
      StreamController<({String userId, String path})>.broadcast();
  static String? _lastUserId;
  static String? _lastPath;
  static DateTime? _lastAt;
  static StreamSubscription<Uri?>? _sub;

  static const Set<String> _tokenParams = {
    'access_token',
    'refresh_token',
    'provider_token',
    'provider_refresh_token',
    'token_hash',
  };

  static Map<String, String> _fragmentParams(Uri uri) {
    try {
      if (uri.fragment.contains('=')) return Uri.splitQueryString(uri.fragment);
    } catch (_) {}
    return const {};
  }

  /// True only for our own callback scheme/host with a PKCE `code` and NO
  /// token-like parameter anywhere (query or fragment). Error links return
  /// false: they never create a session, the resolver shows their dialog.
  static bool isExchangeable(Uri uri) {
    if (uri.scheme != 'io.delwaqty' && uri.scheme != 'io.delwaqty.admin') {
      return false;
    }
    if (uri.host != 'login-callback') return false;
    final q = uri.queryParameters;
    final f = _fragmentParams(uri);
    final code = q['code'];
    if (code == null || code.isEmpty) return false;
    for (final k in _tokenParams) {
      if (q.containsKey(k) || f.containsKey(k)) return false;
    }
    return true;
  }

  /// The URL actually handed to the SDK: only the `code`, nothing else (no
  /// fragment, no other parameters).
  static Uri sanitized(Uri uri) => Uri(
    scheme: uri.scheme,
    host: uri.host,
    path: uri.path,
    queryParameters: {'code': uri.queryParameters['code']!},
  );

  /// Completes with the user id of a PKCE exchange that just succeeded, or
  /// null on timeout. Returns immediately when one finished moments ago.
  static Future<({String userId, String path})?> waitForExchange({
    Duration timeout = const Duration(seconds: 7),
    DateTime Function() now = DateTime.now,
  }) async {
    final at = _lastAt;
    if (at != null && now().difference(at) < _recent) {
      return (userId: _lastUserId!, path: _lastPath ?? '');
    }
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

  static void record(
    String userId, {
    String path = '/activated',
    DateTime? at,
  }) {
    _lastUserId = userId;
    _lastPath = path;
    _lastAt = at ?? DateTime.now();
    if (!_exchanged.isClosed) _exchanged.add((userId: userId, path: path));
  }

  static void resetForTest() {
    _lastUserId = null;
    _lastPath = null;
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
      final clean = sanitized(uri);
      final res = await (exchange ?? auth.getSessionFromUrl)(clean);
      record(res.session.user.id, path: clean.path);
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
