import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:flutter/foundation.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:delwaqty/features/_shared/device_lock/presentation/device_unlock_page.dart';
import 'package:delwaqty/features/provider/capability/presentation/providers/provider_capability_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

final GlobalKey<NavigatorState> providerRootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'provider-root');

final providerGoRouterProvider = Provider<GoRouter>((ref) {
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

  // Re-run the redirect when the account type resolves or switches so a
  // hidden surface is left immediately.
  ref.listen(providerProfileProvider, (previous, next) {
    refreshNotifier.value++;
  });

  ref.onDispose(refreshNotifier.dispose);

  final router = GoRouter(
    navigatorKey: providerRootNavigatorKey,
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      final isAuth = authState is AuthAuthenticated;
      final isPendingVerification =
          authState is AuthEmailConfirmationRequired ||
          authState is AuthPhoneVerification;
      final isVerificationPending = authState is AuthPendingVerification;
      final canAccess = isAuth || isVerificationPending;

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

      final lock = ref.read(deviceLockProvider);
      // App Lock is a device-credential gate; it does not apply to web
      // sessions (B01: the gate was locking admin web users out).
      if (!kIsWeb && lock.hasDeviceAccount && !lock.unlocked) {
        if (state.matchedLocation != '/device-unlock' && !isAuthRoute) {
          return '/device-unlock';
        }
        return null;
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
      if (isAuth && isAuthRoute) {
        return '/merchant-dashboard';
      }
      // Capability guard (UX layer; RLS/RPC remain the enforcement): a stale
      // deep link or notification must not open a surface the account type
      // does not have (e.g. a plumber opening the cashier).
      if (isAuth &&
          !ref
              .read(providerProfileProvider)
              .allowsRoute(state.matchedLocation)) {
        return '/merchant-dashboard';
      }
      return null;
    },
    routes: [
      ...registry.allStandaloneRoutes,
      if (registry.navModules.isNotEmpty) registry.buildShellRoute(),
      ...registry.allShellSubRoutes,
      GoRoute(
        path: '/device-unlock',
        builder: (context, state) => const DeviceUnlockPage(),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Text(
          '${AppLocalizations.of(context).pageNotFound}: ${state.uri}',
        ),
      ),
    ),
  );
  router.routerDelegate.addListener(SnackBarRouteGuard.onRouteChanged);
  return router;
});
