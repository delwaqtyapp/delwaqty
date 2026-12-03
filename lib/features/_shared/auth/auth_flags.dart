/// Client-side auth provider switches.
///
/// The server `auth_methods` settings already gate each provider; these
/// flags hide a provider in the apps even when the server allows it. Flip
/// and the UI returns everywhere at once, no other change needed.
library;

/// Facebook sign-in is off in the apps for now (owner decision 2026-12-03).
/// Set true to show the Facebook button again where the server allows it.
const bool kFacebookSignInEnabled = false;

/// Guest browsing from the welcome page is off for now (owner decision
/// 2026-12-03). Set true to show "Continue as guest" again. Guest mode
/// itself (state, routing, guest UI elsewhere) is untouched.
const bool kGuestBrowsingEnabled = false;
