import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/bootstrap/backend_bootstrap.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/localization/language_sync.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/core/deep_link/deep_link_resolver.dart';
import 'package:delwaqty/core/router/app_router.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/theme_mode_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/email_verified_dialog.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/app_lifecycle_category_refresh.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';
import 'package:delwaqty/shared/widgets/language_picker.dart';
import 'package:delwaqty/services/ota/min_version_gate.dart';
import 'package:delwaqty/services/deep_link/deep_link_service.dart';
import 'package:delwaqty/services/ota/ota_update_dialog.dart';
import 'package:delwaqty/services/push_notification/push_notification_service.dart';

import 'dart:async';

class App extends ConsumerStatefulWidget {
  const App({super.key});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> with WidgetsBindingObserver {
  AuthStateNotifier? _authListenerOwner;
  late final IntroLaunchReadiness _introReadiness = IntroLaunchReadiness();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      // Device lock uses only local secure storage — no network.
      try {
        await ref.read(deviceLockProvider.notifier).init();
      } catch (e) {
        debugPrint('Device lock init failed: $e');
      }

      if (!mounted) return;

      // Auth wiring touches Supabase.instance, which only exists after
      // the backend finished starting. The bootstrap always completes,
      // so this await is always bounded.
      try {
        await ref
            .read(backendBootstrapProvider)
            .ready
            .timeout(const Duration(seconds: 20));
      } catch (_) {}

      if (!mounted) return;

      final authNotifier = ref.read(authStateProvider.notifier);
      _authListenerOwner = authNotifier;
      try {
        authNotifier.startAuthListener();
      } catch (e) {
        debugPrint('Auth listener start failed: $e');
      }
      unawaited(authNotifier.checkAuthStatus());

      // Keeps users.language in step with the language this app renders
      // in, and retries a change the server did not accept yet.
      ref.read(languageSyncProvider);
      unawaited(ref.read(pushNotificationServiceProvider).initialize());
      _startDeepLinkListener();
      unawaited(_checkOtaUpdate());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkOtaUpdate());
  }

  Future<void> _checkOtaUpdate() async {
    if (!mounted) return;
    await Future<void>.delayed(const Duration(seconds: 4));
    if (!mounted) return;
    try {
      final flavor = ref.read(appFlavorProvider);
      await showOtaUpdateIfAvailable(flavor: flavor);
    } catch (e) {
      debugPrint('OTA check failed: $e');
    }
  }

  void _startDeepLinkListener() {
    final service = ref.read(deepLinkServiceProvider);
    service.start();
    service.routes.listen((route) {
      if (route == DeepLinkRoute.loginCallback) {
        _handleLoginCallback();
      } else if (route == DeepLinkRoute.emailActivated) {
        unawaited(_handleEmailActivated());
      } else if (route == DeepLinkRoute.linkExpired) {
        unawaited(_handleLinkExpired());
      } else if (route == DeepLinkRoute.store) {
        _openStore(service.lastStoreId);
      }
    });
    // Cold start: the platform delivers the launching URI through the stream
    // on mobile, but guard the process-dead case explicitly.
    Future<void>.delayed(const Duration(milliseconds: 800), () async {
      final route = await service.initialRoute;
      if (route == DeepLinkRoute.loginCallback && mounted) {
        unawaited(_handleLoginCallback());
      } else if (route == DeepLinkRoute.emailActivated && mounted) {
        unawaited(_handleEmailActivated());
      } else if (route == DeepLinkRoute.linkExpired && mounted) {
        unawaited(_handleLinkExpired());
      } else if (route == DeepLinkRoute.store && mounted) {
        _openStore(service.lastStoreId);
      }
    });
  }

  void _openStore(String? merchantId) {
    if (merchantId == null) return;
    ref.read(goRouterProvider).go('/market/merchant/$merchantId');
  }

  Future<void> _handleLinkExpired() async {
    await handleLinkExpiredDeepLink(
      ref,
      navigatorKey: rootNavigatorKey,
      router: ref.read(goRouterProvider),
    );
  }

  Future<void> _handleEmailActivated() async {
    await handleEmailActivatedDeepLink(
      ref,
      navigatorKey: rootNavigatorKey,
      router: ref.read(goRouterProvider),
    );
  }

  Future<void> _handleLoginCallback() async {
    await handleEmailConfirmedDeepLink(ref, navigatorKey: rootNavigatorKey);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authListenerOwner?.stopAuthListener();
    _introReadiness.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final goRouter = ref.watch(goRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    final localeSelection = ref.watch(localeSelectionProvider);

    return AppLifecycleCategoryRefresh(
      child: MaterialApp.router(
        builder: (context, child) => IntroLaunchGate(
          readiness: _introReadiness,
          child: FirstRunLanguageGate(
            selection: localeSelection,
            onPickLanguage: (code) => ref
                .read(localeSelectionProvider.notifier)
                .setLocale(Locale(code)),
            onPickPhone: () =>
                ref.read(localeSelectionProvider.notifier).usePhoneLanguage(),
            // A null Router child is not a first route frame. The reporter
            // stays mounted and holds the intro until a real child appears.
            child: MinVersionGate(
              child: IntroFirstRouteFrameReporter(
                readiness: _introReadiness,
                child: child,
              ),
            ),
          ),
        ),
        title: 'Delwaqty',
        debugShowCheckedModeBanner: false,
        // Owner approved unfreezing the customer app to the Arabic-first
        // text rhythm (unified design proposal 3, 2026-12-04).
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: themeMode,
        routerConfig: goRouter,
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    );
  }
}
