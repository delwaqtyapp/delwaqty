import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/login_page.dart';
import 'package:delwaqty/features/customer/welcome/presentation/pages/welcome_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

import '../../../../helpers/golden_harness.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

/// The server still reports Facebook as allowed; the client flag
/// (kFacebookSignInEnabled = false) must hide the button anyway, with the
/// Google row unchanged. Goldens pin the layout in EN/AR x light/dark so the
/// flag flip back later is one line.
void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<void> pump(
    WidgetTester tester, {
    required Widget home,
    required Locale locale,
    required bool dark,
  }) async {
    setGoldenViewport(tester, size: const Size(390, 1000));
    AuthKit.debugPickScene(Brightness.light, 0);
    AuthKit.debugPickScene(Brightness.dark, 0);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appFlavorProvider.overrideWithValue(AppFlavor.customer),
          authStateProvider.overrideWith(_FakeAuthNotifier.new),
          authMethodsProvider.overrideWith(
            (ref) async =>
                const AuthMethods(email: true, google: true, facebook: true),
          ),
          biometricAuthStoreProvider.overrideWithValue(
            BiometricAuthStore(const FlutterSecureStorage()),
          ),
          sharedPreferencesProvider.overrideWithValue(
            SharedPreferencesService(await SharedPreferences.getInstance()),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          darkTheme: AppTheme.darkTheme(fontFamily: 'Cairo'),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: RepaintBoundary(key: const ValueKey('capture'), child: home),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() async {
      final ctx = tester.element(find.byKey(const ValueKey('capture')));
      for (final asset in [
        AuthKit.sceneFor(Brightness.light),
        AuthKit.sceneFor(Brightness.dark),
        AuthKit.logoAssetLight,
        AuthKit.logoAssetDark,
        'assets/branding/google_logo.png',
        'assets/branding/facebook_logo.png',
      ]) {
        await precacheImage(AssetImage(asset), ctx);
      }
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  final variants = <String, ({Locale locale, bool dark})>{
    'en_light': (locale: const Locale('en'), dark: false),
    'en_dark': (locale: const Locale('en'), dark: true),
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  for (final e in variants.entries) {
    testWidgets('login page hides Facebook ${e.key}', (tester) async {
      await pump(
        tester,
        home: const LoginPage(),
        locale: e.value.locale,
        dark: e.value.dark,
      );
      expect(find.byIcon(Icons.facebook_rounded), findsNothing);
      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/login_no_facebook_${e.key}.png',
      );
    });
    testWidgets('welcome page hides Facebook ${e.key}', (tester) async {
      await pump(
        tester,
        home: const WelcomePage(),
        locale: e.value.locale,
        dark: e.value.dark,
      );
      final l10n = lookupAppLocalizations(e.value.locale);
      expect(find.byIcon(Icons.facebook_rounded), findsNothing);
      expect(find.text(l10n.welcomeGuestButton), findsNothing);
      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/welcome_no_facebook_${e.key}.png',
      );
    });
  }
}
