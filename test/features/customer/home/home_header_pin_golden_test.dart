import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/golden_harness.dart';

/// Goldens for the location pin beside the bell (alternative B, Founder
/// approval 2026-12-17): AR/EN x light/dark with the bubble closed, the
/// bubble open in AR light and EN dark (the pointer must land under the
/// pin), and a 320dp AR light shot where the centred lockup must stay
/// whole. The header renders over the landmark photo, as shipped.
class _GuestAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

Widget _app({required String locale, required bool dark, required Size size}) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(_GuestAuth.new),
      homeAreaProvider.overrideWith((ref) async {
        await ref.watch(homeConfirmDoneProvider.future);
        return const HomeArea(
          regionId: 'r1',
          nameAr: 'منشية الشيخ عبد الرحمن',
          nameEn: 'Manshiyat El-Sheikh',
          markazAr: 'مركز كفر سعد',
          markazEn: 'Kafr Saad',
          governorateAr: 'دمياط',
          governorateEn: 'Damietta',
        );
      }),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: dark
          ? AppTheme.darkTheme(fontFamily: 'Cairo')
          : AppTheme.lightTheme(fontFamily: 'Cairo'),
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: Builder(
          builder: (context) => Scaffold(
            body: SingleChildScrollView(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Image.asset(
                      HomeGlass.backgroundAsset(
                        dark ? Brightness.dark : Brightness.light,
                      ),
                      fit: BoxFit.cover,
                    ),
                  ),
                  const HomeTopArea(),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester, {required bool dark}) async {
  await tester.runAsync(() async {
    final ctx = tester.element(find.byType(HomeTopArea));
    await precacheImage(
      AssetImage(
        HomeGlass.backgroundAsset(dark ? Brightness.dark : Brightness.light),
      ),
      ctx,
    );
    await precacheImage(
      AssetImage(
        HomeGlass.heroAsset(dark ? Brightness.dark : Brightness.light),
      ),
      ctx,
    );
    await precacheImage(
      AssetImage(
        dark
            ? 'assets/branding/logo_horizontal_light.webp'
            : 'assets/branding/logo_horizontal.webp',
      ),
      ctx,
    );
  });
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
  });

  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      final variant = '${loc}_${dark ? 'dark' : 'light'}';
      testWidgets('header pin golden ($variant)', (tester) async {
        setGoldenViewport(tester);
        await tester.pumpWidget(
          _app(locale: loc, dark: dark, size: const Size(390, 844)),
        );
        await _settle(tester, dark: dark);
        expect(tester.takeException(), isNull);
        await expectGoldenMatches(
          tester,
          find.byType(HomeTopArea),
          'goldens/home_header_pin_$variant.png',
        );
      });
    }
  }

  for (final (loc, dark) in [('ar', false), ('en', true)]) {
    final variant = '${loc}_${dark ? 'dark' : 'light'}';
    testWidgets('header pin bubble golden ($variant)', (tester) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _app(locale: loc, dark: dark, size: const Size(390, 844)),
      );
      await _settle(tester, dark: dark);
      await tester.tap(find.byIcon(Icons.location_on_rounded));
      // Outlast the 300ms AnimatedSize in two frames (a single long
      // pump only starts it), without reaching the 7s auto-collapse.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
      await expectGoldenMatches(
        tester,
        find.byType(HomeTopArea),
        'goldens/home_header_pin_bubble_$variant.png',
      );
    });
  }

  testWidgets('header pin golden at 320dp (ar light)', (tester) async {
    setGoldenViewport(tester, size: const Size(320, 700));
    await tester.pumpWidget(
      _app(locale: 'ar', dark: false, size: const Size(320, 700)),
    );
    await _settle(tester, dark: false);
    expect(tester.takeException(), isNull);
    await expectGoldenMatches(
      tester,
      find.byType(HomeTopArea),
      'goldens/home_header_pin_320_ar_light.png',
    );
  });
}
