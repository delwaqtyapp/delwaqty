import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:flutter/foundation.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/core/auth/admin_access.dart';
import 'package:delwaqty/core/router/route_not_found_page.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:delwaqty/features/_shared/device_lock/presentation/device_unlock_page.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);

final goRouterProvider = Provider<GoRouter>((ref) {
  final registry = FeatureRegistry.instance;
  final refreshNotifier = ValueNotifier<int>(0);

  ref.listen<bool>(passwordRecoveryPendingProvider, (previous, next) {
    refreshNotifier.value++;
  });

  ref.listen<AuthState>(authStateProvider, (previous, next) {
    refreshNotifier.value++;
  });

  ref.listen(deviceLockProvider, (previous, next) {
    refreshNotifier.value++;
  });

  ref.onDispose(refreshNotifier.dispose);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      final isAuth = authState is AuthAuthenticated;
      final isGuest = authState is AuthGuest;
      final isPendingVerification =
          authState is AuthEmailConfirmationRequired ||
          authState is AuthPhoneVerification;
      final isVerificationPending = authState is AuthPendingVerification;
      final canAccess = isAuth || isGuest || isPendingVerification;

      final isSplash = state.matchedLocation == '/splash';
      final isOnboarding = state.matchedLocation == '/onboarding';
      final isWelcome = state.matchedLocation == '/welcome';
      final isAuthRoute =
          state.matchedLocation == '/login' ||
          state.matchedLocation == '/register' ||
          state.matchedLocation == '/forgot-password' ||
          state.matchedLocation == '/terms' ||
          state.matchedLocation == resetPasswordRoute;
      final isVerificationPendingRoute =
          state.matchedLocation == '/pending-verification';

      final restrictedRoutes = [
        '/market/checkout',
        '/market/orders',
        '/market/favorites',
        '/orders',
        '/my-reservations',
        '/profile/addresses',
      ];
      final isRestricted = restrictedRoutes.any(
        (r) => state.matchedLocation.startsWith(r),
      );

      final isAdminRoute = state.matchedLocation.startsWith('/admin');
      final isAdmin =
          isAuth &&
          authState.whenOrNull(authenticated: (user) => user.isAdmin) == true;

      if (isSplash || isOnboarding) return null;

      // A recovery link signed a temporary session in: stay on the
      // set-new-password screen until it is finished or cancelled.
      final recoveryPending = ref.read(passwordRecoveryPendingProvider);
      if (recoveryPending || state.matchedLocation == resetPasswordRoute) {
        return recoveryRedirect(
          pending: recoveryPending,
          location: state.matchedLocation,
        );
      }

      // App Lock gate: re-verify on every cold start when a device account
      // (locally stored credentials) exists.
      final lock = ref.read(deviceLockProvider);
      // App Lock is a device-credential gate; it does not apply to web
      // sessions (B01: the gate was locking admin web users out).
      if (!kIsWeb && lock.isLocked) {
        return deviceLockRedirect(
          isWeb: kIsWeb,
          lock: lock,
          location: state.matchedLocation,
        );
      }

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
        return '/home';
      }
      if (isAuth && isAuthRoute) {
        return '/home';
      }
      return null;
    },
    routes: [
      ...registry.allStandaloneRoutes,
      registry.buildShellRoute(),
      ...registry.allShellSubRoutes,
      GoRoute(
        path: '/device-unlock',
        builder: (context, state) => const DeviceUnlockPage(),
      ),
    ],
    // A location this app has no route for: a stale push, an old deep link, or
    // a notification written for another app context. It gets a real screen
    // with a way home, not bare text (911).
    errorBuilder: (context, state) =>
        RouteNotFoundPage(location: state.uri.toString()),
  );
  router.routerDelegate.addListener(SnackBarRouteGuard.onRouteChanged);
  return router;
});
