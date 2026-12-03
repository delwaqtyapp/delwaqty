/// Pure deep-link resolution core for the app's custom URL scheme.
///
/// The app owns `io.delwaqty://...` (declared in `AndroidManifest.xml` and
/// configured as Supabase auth `site_url`/`uri_allow_list`, see
/// docs/DECISION_LOG.md ADR-040 / ADR-065). supabase_flutter already consumes
/// auth-callback links (PKCE `code`/`access_token`) on its own `AppLinks`
/// subscription, so this resolver must NOT re-consume those parameters. It
/// only classifies an inbound URI into a navigation target after the session
/// has resolved.
library;

enum DeepLinkRoute {
  /// `io.delwaqty://login-callback` — email-confirm / OAuth return. The auth
  /// SDK completes the exchange; the app should then let the router's auth
  /// redirect land the user on the correct page (pending verification or home).
  loginCallback,

  /// `io.delwaqty://login-callback/activated` is the redirect of the signup
  /// activation email. The app signs the temporary session out and shows the
  /// login page with an "account active" message.
  emailActivated,

  /// `io.delwaqty://login-callback` carrying `type=recovery`: the password
  /// reset email. The auth SDK signs the temporary session in and raises its
  /// recovery event; the app must show the set-new-password screen, never the
  /// "email verified" dialog.
  passwordRecovery,

  /// `io.delwaqty://login-callback...` carrying `error_code=otp_expired`: an
  /// activation or reset link that was already used or has expired. The app
  /// tells the user to request a new one.
  linkExpired,

  /// `io.delwaqty://store/<merchantId>` — a shared store link. The customer
  /// app navigates to the store page; other flavors ignore it.
  store,
}

class DeepLinkResolver {
  const DeepLinkResolver();

  static const String _scheme = 'io.delwaqty';

  /// The admin flavor owns its own scheme (see its AndroidManifest).
  static const String _adminScheme = 'io.delwaqty.admin';
  static const String _callbackHost = 'login-callback';

  /// Classifies [uri] into a [DeepLinkRoute] or `null` when the URI is not a
  /// Delwaqty deep link.
  ///
  /// Allowlist rules:
  ///   * scheme must be exactly `io.delwaqty` (customer/driver/provider) or
  ///     `io.delwaqty.admin` (admin flavor)
  ///   * host `login-callback` -> [DeepLinkRoute.loginCallback]
  ///   * unknown hosts are rejected (never trust arbitrary URIs).
  static DeepLinkRoute? resolve(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (!uri.hasScheme ||
        (uri.scheme != _scheme && uri.scheme != _adminScheme)) {
      return null;
    }
    if (!uri.hasAuthority) return null;
    return switch (uri.host) {
      _callbackHost when _isExpired(uri) => DeepLinkRoute.linkExpired,
      _callbackHost when _isRecovery(uri) => DeepLinkRoute.passwordRecovery,
      // Only a link that carries a fresh session (implicit fragment tokens or
      // a PKCE code) counts as an activation; a bare /activated link from
      // anywhere else must not sign the user out.
      _callbackHost when uri.path == '/activated' && _carriesSession(uri) =>
        DeepLinkRoute.emailActivated,
      _callbackHost => DeepLinkRoute.loginCallback,
      _storeHost when _storeId(uri) != null => DeepLinkRoute.store,
      _ => null,
    };
  }

  static const String _storeHost = 'store';

  /// The merchant id of a `io.delwaqty://store/<id>` link, or null when the
  /// value is not one. Mirrors the allowlist in [resolve]: correct scheme,
  /// host `store`, non-empty first path segment.
  static String? storeId(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        (uri.scheme != _scheme && uri.scheme != _adminScheme) ||
        !uri.hasAuthority ||
        uri.host != _storeHost) {
      return null;
    }
    return _storeId(uri);
  }

  static String? _storeId(Uri uri) =>
      uri.pathSegments.isEmpty || uri.pathSegments.first.trim().isEmpty
      ? null
      : uri.pathSegments.first;

  static Map<String, String> _params(Uri uri) => {
    ...uri.queryParameters,
    if (uri.fragment.contains('=')) ...Uri.splitQueryString(uri.fragment),
  };

  /// Only the "link used or expired" error: other callback errors (for
  /// example a cancelled Google sign-in) keep the plain login-callback route.
  static bool _isExpired(Uri uri) =>
      _params(uri)['error_code'] == 'otp_expired';

  static bool _isRecovery(Uri uri) =>
      uri.queryParameters['type'] == 'recovery' ||
      Uri.splitQueryString(
            uri.fragment.contains('=') ? uri.fragment : '',
          )['type'] ==
          'recovery';

  static bool _carriesSession(Uri uri) =>
      uri.fragment.contains('access_token=') ||
      uri.queryParameters.containsKey('code') ||
      uri.queryParameters.containsKey('token_hash');
}
