import 'package:delwaqty/l10n/app_localizations.dart';

/// Friendly text for a failed email sign-up. The server's own wording (hook
/// errors and GoTrue rate limits) is only matched here, never shown.
String signupErrorText(AppLocalizations l10n, String? message) {
  final m = (message ?? '').toLowerCase();
  if (m.contains('signup_busy')) return l10n.authSignupBusy;
  if (m.contains('email_signup_not_allowed')) {
    return l10n.authSignupClosedBody;
  }
  if (m.contains('over_email_send_rate_limit') ||
      m.contains('email rate limit') ||
      m.contains('rate limit') ||
      m.contains('only request this after') ||
      m.contains('too many requests')) {
    return l10n.authSignupWait;
  }
  return l10n.authSignupFailed;
}
