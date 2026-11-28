import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String resetPasswordRoute = '/reset-password';

/// "A password-recovery link signed a temporary session in and the member has
/// not set a new password yet."
///
/// This lives OUTSIDE Riverpod on purpose: the app resets its whole provider
/// scope whenever the signed-in user id changes (see AuthScopeGate), and a
/// recovery link changes it from none to the member, so any in-scope state set
/// by the recovery event is lost. The flag is also persisted (keyed by the
/// user id) so killing the app after tapping the link keeps the member on the
/// set-new-password screen instead of leaving a live session open.
class RecoveryGate {
  RecoveryGate._();

  static const String _key = 'password_recovery_pending_user';

  /// True while the set-new-password screen must stay up.
  static final ValueNotifier<bool> pending = ValueNotifier<bool>(false);

  /// One-shot notice for the login screen after a successful reset.
  static final ValueNotifier<bool> changedNotice = ValueNotifier<bool>(false);

  static Future<void> mark(String userId) async {
    pending.value = true;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, userId);
    } catch (_) {}
  }

  static Future<void> clear() async {
    pending.value = false;
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_key);
    } catch (_) {}
  }

  static bool _armed = false;

  /// Call BEFORE Supabase initializes. When the app was cold-started from a
  /// recovery link, the SDK consumes that link inside its own initialize and
  /// raises the recovery event before anything can subscribe, so remember now
  /// that the launching link is a recovery link: either it says so
  /// (`type=recovery`) or it is a PKCE `?code=` link and the stored code
  /// verifier is the one the reset request tagged as a password recovery.
  static Future<void> armFromLaunchLink({
    Future<Uri?> Function()? initialLink,
  }) async {
    _armed = false;
    try {
      final uri = await (initialLink ?? AppLinks().getInitialLink)();
      if (uri == null || uri.host != 'login-callback') {
        return;
      }
      if (uri.queryParameters['type'] == 'recovery' ||
          uri.fragment.contains('type=recovery')) {
        _armed = true;
        return;
      }
      if (!uri.queryParameters.containsKey('code')) {
        return;
      }
      final p = await SharedPreferences.getInstance();
      final verifier = (p.getString('supabase.auth.token-code-verifier') ?? '')
          .toLowerCase()
          .replaceAll('_', '');
      _armed = verifier.endsWith('/passwordrecovery');
    } catch (_) {
      _armed = false;
    }
  }

  /// Call right after Supabase initialized: if the launching link was a
  /// recovery link and it produced a session, mark the member as pending.
  static Future<void> finishLaunch(String? userId) async {
    final armed = _armed;
    _armed = false;
    if (armed && userId != null) {
      await mark(userId);
    }
  }

  /// Startup: keep the flag only when the persisted session is still the
  /// member the recovery link signed in.
  static Future<void> restore(String? currentUserId) async {
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getString(_key);
      if (saved == null) return;
      if (currentUserId != null && saved == currentUserId) {
        pending.value = true;
      } else {
        await p.remove(_key);
        pending.value = false;
      }
    } catch (_) {}
  }

  @visibleForTesting
  static void resetForTest() {
    _armed = false;
    pending.value = false;
    changedNotice.value = false;
  }
}

/// Riverpod view of [RecoveryGate.pending] (rebuilds routers on change and
/// survives scope resets because the source is static).
final passwordRecoveryPendingProvider = Provider<bool>((ref) {
  void listener() => ref.invalidateSelf();
  RecoveryGate.pending.addListener(listener);
  ref.onDispose(() => RecoveryGate.pending.removeListener(listener));
  return RecoveryGate.pending.value;
});

/// Router guard shared by every flavor. Returns the location to redirect to,
/// or null when the current location is already right.
String? recoveryRedirect({required bool pending, required String location}) {
  if (pending)
    return location == resetPasswordRoute ? null : resetPasswordRoute;
  // Recovery finished (or was cancelled): never leave the member on the page.
  return location == resetPasswordRoute ? '/login' : null;
}
