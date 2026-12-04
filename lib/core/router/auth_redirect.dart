import 'package:flutter/foundation.dart';
import 'package:delwaqty/core/auth/admin_access.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';

/// Pure router decisions for the auth gate (T3/T4, 2026-12-04).
///
/// The `GoRouter` redirect used to treat an UNDECIDED auth state (the
/// persisted session still restoring) as "signed out": every redirect
/// evaluation while the restore was running sent the member to `/welcome`,
/// and the intro always forced `/login` — so a signed-in member saw a
/// welcome/login flash on every cold start, a deep link lost its target, and
/// any late auth transition (for example a token-refresh re-check setting
/// the state back to loading) yanked the member off whatever page they were
/// on, back to `/home`.
///
/// These decisions live in pure functions so they are unit-testable without
/// pumping the whole app (`test/core/router/auth_redirect_test.dart`).
/// `app_router.dart` delegates its redirect to [resolveAuthRedirect] and
/// its initial location to [resolveInitialLocation].

/// Whether the auth restore has produced a decision yet.
///
/// The restore can take ~10-20s on a cold start (backend bootstrap, token
/// refresh, profile fetch). While the state is initial, loading, or error,
/// the app does not know whether the member is signed in, so the router
/// must decide nothing — see [resolveAuthRedirect].
bool isAuthRestoreSettled(AuthState authState) {
  return authState is AuthAuthenticated ||
      authState is AuthGuest ||
      authState is AuthUnauthenticated ||
      authState is AuthPendingVerification ||
      authState is AuthEmailConfirmationRequired ||
      authState is AuthPhoneVerification;
}

/// The location the router should redirect to, or null to stay put.
///
/// Mirrors the previous inline redirect exactly, except for two changes:
/// - while the auth restore has not settled ([isAuthRestoreSettled] is
///   false), return null: the member stays exactly where they are — on the
///   deep link they opened, or on the splash — instead of being bounced to
///   `/welcome` for a session that turns out to exist.
/// - a signed-in member on `/welcome` is sent on to [postAuthRoute], the
///   same as on an auth route: `/welcome` is only a waiting room (the
///   splash safety timer may land there), never a place to strand a
///   signed-in member.
String? resolveAuthRedirect({
  required AuthState authState,
  required String location,
  required bool recoveryPending,
  required DeviceLockState deviceLock,
  required bool isWeb,
  required String postAuthRoute,
}) {
  if (location == '/splash' || location == '/onboarding') return null;

  // A recovery link signed a temporary session in: stay on the
  // set-new-password screen until it is finished or cancelled.
  if (recoveryPending || location == resetPasswordRoute) {
    return recoveryRedirect(pending: recoveryPending, location: location);
  }

  // App Lock gate: re-verify on every cold start when a device account
  // (locally stored credentials) exists.
  if (!isWeb && deviceLock.isLocked) {
    return deviceLockRedirect(
      isWeb: isWeb,
      lock: deviceLock,
      location: location,
    );
  }

  // The restore has not settled yet: decide nothing.
  if (!isAuthRestoreSettled(authState)) return null;

  final isAuth = authState is AuthAuthenticated;
  final isGuest = authState is AuthGuest;
  final isPendingVerification =
      authState is AuthEmailConfirmationRequired ||
      authState is AuthPhoneVerification;
  final isVerificationPending = authState is AuthPendingVerification;
  final canAccess = isAuth || isGuest || isPendingVerification;

  final isWelcome = location == '/welcome';
  final isAuthRoute =
      location == '/login' ||
      location == '/register' ||
      location == '/forgot-password' ||
      location == '/terms' ||
      location == resetPasswordRoute;
  final isVerificationPendingRoute = location == '/pending-verification';

  const restrictedRoutes = [
    '/market/checkout',
    '/market/orders',
    '/market/favorites',
    '/orders',
    '/my-reservations',
    '/profile/addresses',
  ];
  final isRestricted = restrictedRoutes.any((r) => location.startsWith(r));

  final isAdminRoute = location.startsWith('/admin');
  final isAdmin =
      isAuth &&
      authState.whenOrNull(authenticated: (user) => user.isAdmin) == true;

  if (isVerificationPending && !isVerificationPendingRoute) {
    return '/pending-verification';
  }

  if (isPendingVerification && !isAuthRoute) {
    return '/register';
  }

  if (!canAccess && !isAuthRoute && !isWelcome) {
    return '/welcome';
  }
  if (isGuest && isRestricted) {
    return '/login';
  }
  if (isAdminRoute && !isAdmin) {
    return postAuthRoute;
  }
  if (isAuth && (isAuthRoute || isWelcome)) {
    return postAuthRoute;
  }
  return null;
}

/// Launch/auth screens: never a cold-start deep link. Booting on one of
/// these plays the intro and lets the splash page route once the auth
/// restore settles.
const Set<String> _launchScreens = {
  '/',
  '/splash',
  '/onboarding',
  '/welcome',
  '/login',
  '/register',
  '/forgot-password',
  '/terms',
  '/pending-verification',
  '/device-unlock',
  resetPasswordRoute,
};

/// Reads the browser URL the app cold-started with (web only).
///
/// With the hash routing the app uses, `https://host/#/market/merchant/<id>`
/// arrives here as fragment `/market/merchant/<id>`. This MUST be read
/// before the router is created: creating the router rewrites the URL to
/// the initial location, after which the launch path is gone. Returns null
/// off-web or when the app launched on a bare URL.
String? readLaunchPath() {
  if (!kIsWeb) return null;
  final fragment = Uri.base.fragment;
  if (fragment.isNotEmpty) return fragment;
  final path = Uri.base.path;
  if (path.isNotEmpty && path != '/') return path;
  return null;
}

/// The router's initial location for a cold start.
///
/// A launch on a real screen (a deep link such as `/market/merchant/<id>`,
/// or a reload on `/home`'s siblings like `/market/cart`) boots directly
/// on that screen — the redirect holds the member there while the auth
/// restore settles, instead of the intro forcing `/login` and the redirect
/// forcing `/home`. Any other launch plays the intro (`/splash`) and the
/// splash page routes once the restore settles. Skipping the intro on a
/// deep-link launch is deliberate: a notification/deep-link tap promises
/// the target screen, not a 5.6s brand film.
String resolveInitialLocation({required String? launchPath}) {
  final raw = launchPath;
  if (raw == null || raw.isEmpty) return '/splash';
  final path = raw.split('?').first;
  if (path.isEmpty || !path.startsWith('/')) return '/splash';
  if (_launchScreens.contains(path)) return '/splash';
  return path;
}
