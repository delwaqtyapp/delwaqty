import 'package:delwaqty/l10n/app_localizations.dart';

/// What to tell a villager when an email sign-up fails.
///
/// [offerSignIn] is true only for the unexplained failure: we cannot say
/// whether the address already has an account, so the message points at the
/// two ways forward without confirming or denying that the account exists.
typedef SignupErrorText = ({String text, bool offerSignIn});

/// Friendly text for a failed email sign-up. The server's own wording (hook
/// errors and GoTrue rate limits) is only matched here, never shown.
SignupErrorText signupErrorText(AppLocalizations l10n, String? message) {
  final m = (message ?? '').toLowerCase();
  if (m.contains('signup_busy')) {
    return (text: l10n.authSignupBusy, offerSignIn: false);
  }
  if (m.contains('email_signup_not_allowed')) {
    return (text: l10n.authSignupClosedBody, offerSignIn: false);
  }
  if (m.contains('over_email_send_rate_limit') ||
      m.contains('email rate limit') ||
      m.contains('rate limit') ||
      m.contains('only request this after') ||
      m.contains('too many requests')) {
    return (text: l10n.authSignupWait, offerSignIn: false);
  }
  return (text: l10n.authSignupFailed, offerSignIn: true);
}
