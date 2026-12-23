import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/register_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

import '../../../../helpers/golden_harness.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('Arabic registration consent link remains a link at 2x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AuthKit.debugPickScene(Brightness.light, 0);
    AuthKit.debugPickScene(Brightness.dark, 0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuthNotifier.new),
          authMethodsProvider.overrideWith(
            (ref) async => const AuthMethods(email: true),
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
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const RegisterPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale('ar'));
    final consentLink = find.text(l10n.authTermsLink);
    expect(consentLink, findsOneWidget);
    await tester.ensureVisible(consentLink);
    await tester.pumpAndSettle();
    final linkText = tester.widget<Text>(consentLink);
    expect(linkText.style?.decoration, isNot(TextDecoration.underline));
    expect(linkText.style?.fontWeight, FontWeight.w800);
    expect(
      linkText.style?.color,
      AuthTone.of(tester.element(consentLink)).link,
    );
    expect(Directionality.of(tester.element(consentLink)), TextDirection.rtl);
    final linkRect = tester.getRect(consentLink);
    expect(linkRect.top, greaterThanOrEqualTo(0));
    expect(linkRect.bottom, lessThanOrEqualTo(700));
    final linkGesture = find
        .ancestor(of: consentLink, matching: find.byType(GestureDetector))
        .first;
    expect(tester.widget<GestureDetector>(linkGesture).onTap, isNotNull);
  });
}
