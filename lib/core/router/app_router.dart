import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:flutter/foundation.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/core/router/auth_redirect.dart';
import 'package:delwaqty/core/router/post_auth_route.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:delwaqty/features/_shared/device_lock/presentation/device_unlock_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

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
    // A cold start on a real screen (a deep link, or a reload on a content
    // route) boots directly on that screen: the redirect holds the member
    // there while the auth restore settles. Any other launch plays the
    // intro and the splash page routes once the restore settles.
    initialLocation: resolveInitialLocation(launchPath: readLaunchPath()),
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      return resolveAuthRedirect(
        authState: ref.read(authStateProvider),
        location: state.matchedLocation,
        recoveryPending: ref.read(passwordRecoveryPendingProvider),
        deviceLock: ref.read(deviceLockProvider),
        isWeb: kIsWeb,
        postAuthRoute: postAuthRoute(ref.read(appFlavorProvider)),
      );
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
