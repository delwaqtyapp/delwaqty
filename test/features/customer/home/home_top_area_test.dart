import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/app_icons.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GuestAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

Widget _app({required bool doubtful, String locale = 'en'}) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(_GuestAuth.new),
      homeAreaProvider.overrideWith((ref) async {
        final done = await ref.watch(homeConfirmDoneProvider.future);
        return HomeArea(
          regionId: 'r1',
          nameAr: 'منشية الشيخ عبد الرحمن',
          nameEn: 'Manshiyat El-Sheikh',
          markazAr: 'مركز كفر سعد',
          markazEn: 'Kafr Saad',
          governorateAr: 'دمياط',
          governorateEn: 'Damietta',
          doubtful: doubtful && !done,
        );
      }),
    ],
    child: MaterialApp(
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.lightTheme(),
      home: const Scaffold(body: SingleChildScrollView(child: HomeTopArea())),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('confident area: chip shows the village, no confirm card', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('doubtful area: card shows, Yes saves it for good', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: true));
    await _settle(tester);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsOneWidget);

    await tester.tap(find.text('Yes'));
    await _settle(tester);
    expect(find.text('Your area is saved'), findsOneWidget);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    expect(find.text('Your area is saved'), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('home_area_confirmed_region_v1'), 'r1');
    expect(prefs.getBool('home_area_confirm_done_v1_guest'), isTrue);

    // A fresh start: still gone.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(doubtful: true));
    await _settle(tester);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsNothing);
  });

  testWidgets('dismissing the card is permanent', (tester) async {
    await tester.pumpWidget(_app(doubtful: true));
    await _settle(tester);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await _settle(tester);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('home_area_confirm_done_v1_guest'), isTrue);
    expect(prefs.getString('home_area_confirmed_region_v1'), isNull);
  });

  testWidgets('search and location panels open one at a time', (tester) async {
    await tester.pumpWidget(_app(doubtful: true));
    await _settle(tester);

    await tester.tap(find.text('Search'));
    await _settle(tester);
    expect(find.text('Restaurants near you'), findsOneWidget);
    expect(find.text('Supermarkets'), findsOneWidget);
    expect(find.text('Fruit & veg'), findsOneWidget);
    // The card stays under the search.
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsOneWidget);

    await tester.tap(find.byTooltip('Close search'));
    await _settle(tester);
    await tester.tap(find.text('Manshiyat El-Sheikh'));
    await _settle(tester);
    expect(find.text('Kafr Saad \u2022 Damietta'), findsOneWidget);
    expect(find.text('Choose another area'), findsOneWidget);
    expect(find.text('Restaurants near you'), findsNothing);
    // The card folds into the panel: the question appears once, in the panel.
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsOneWidget);
  });

  testWidgets('Arabic at 320dp and 1.5x text does not overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 700),
          textScaler: TextScaler.linear(1.5),
        ),
        child: _app(doubtful: true, locale: 'ar'),
      ),
    );
    await _settle(tester);
    expect(find.text('هل أنت في منشية الشيخ عبد الرحمن؟'), findsOneWidget);
    await tester.tap(find.text('دوّر'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  for (final loc in ['ar', 'en']) {
    testWidgets('menu button sits on the right, bell on the left ($loc)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(doubtful: false, locale: loc));
      await _settle(tester);
      final menu = tester.getCenter(find.byIcon(AppIcons.navDrawer));
      final bell = tester.getCenter(find.byIcon(Icons.notifications_outlined));
      expect(menu.dx, greaterThan(180));
      expect(bell.dx, lessThan(180));
      expect(tester.takeException(), isNull);
    });
  }
}
