/// Client-side auth provider switches.
///
/// The server `auth_methods` settings already gate each provider; these
/// flags hide a provider in the apps even when the server allows it. Flip
/// and the UI returns everywhere at once, no other change needed.
///
/// THE SERVER'S DEFAULTS ARE ALL OFF (1364). `public.auth_methods()` answers
/// false for every method `platform_settings.feature_flags` does not name, and
/// `before_user_created` gates sign-ups on that same answer. So a method this
/// app does not see in the flags is not "on by default" - it is off, and the
/// client must never treat a missing flag as enabled. Turning a method on is
/// one key in feature_flags, set deliberately by someone who means it; it is
/// not a code change and it is not this file's decision.
library;

/// Facebook sign-in is off in the apps for now (owner decision 2026-12-03).
/// Set true to show the Facebook button again where the server allows it.
const bool kFacebookSignInEnabled = false;

/// Guest browsing from the welcome page is off for now (owner decision
/// 2026-12-03). Set true to show "Continue as guest" again. Guest mode
/// itself (state, routing, guest UI elsewhere) is untouched.
const bool kGuestBrowsingEnabled = false;
