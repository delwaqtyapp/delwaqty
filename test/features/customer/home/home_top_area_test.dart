import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/core/theme/app_icons.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/floating_glass_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GuestAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

Widget _app({
  required bool doubtful,
  String locale = 'en',
  bool autoDetected = false,
}) {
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
          autoDetected: autoDetected,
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

/// Header behavior under D-1206-06 / D-1206-08 (the code does NOT revert):
/// the menu sits at the start edge and the bell + search at the end edge,
/// so Arabic (RTL) puts the menu on the right and the bell on the left,
/// and English mirrors it. The location chip at the bottom of the skyline
/// ALWAYS shows the area name; expanding it shows the name a second time
/// in the pill, and opening the location panel shows it a third time as
/// the panel title. So the exact-name count is 1 collapsed, 2 expanded,
/// 3 with the panel open — count the names, not the chip state, and use
/// `.last` when tapping the pill's name while the chip's is also up.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('menu and bell hit areas are 44x44 inside the header row', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // Measured in situ: the header row must not clamp the 44dp hit area
    // FloatingGlassCircleButton asks for around its 36dp circle.
    expect(
      tester.getSize(find.byType(FloatingMenuCircleButton)),
      const Size(44, 44),
    );
    expect(
      tester.getSize(find.byType(FloatingNotificationCircleButton)),
      const Size(44, 44),
    );
  });

  testWidgets('first auto-detected fix opens the chip once, then it folds '
      'after 7 s and stays collapsed', (tester) async {
    await tester.pumpWidget(_app(doubtful: false, autoDetected: true));
    await _settle(tester);
    // Open: the chip shows the name and the expanded pill repeats it.
    expect(find.text('Manshiyat El-Sheikh'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Manshiyat El-Sheikh'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
    // Folded: the pill is gone, the chip still shows the saved name.
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    // A rebuild does not open it again.
    await tester.pumpWidget(_app(doubtful: false, autoDetected: true));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
  });

  testWidgets('a saved (not auto-detected) area shows in the chip and never '
      'opens by itself', (tester) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // The chip always shows the saved area name; the expanded pill (and
    // its collapse control) never appears on its own.
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    expect(find.bySemanticsLabel('Hide location'), findsNothing);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsNothing);
  });

  testWidgets('touching the chip restarts the 7 s timer; the collapse icon '
      'folds it at once', (tester) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // Collapsed: the chip alone shows the name.
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.location_on_rounded));
    await _settle(tester);
    // Expanded: the pill repeats the name.
    expect(find.text('Manshiyat El-Sheikh'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 5));
    // Tapping the pill's name opens the panel (timer paused while it is
    // up). The pill's name is the last match: chip first, pill second.
    await tester.tap(find.text('Manshiyat El-Sheikh').last);
    await _settle(tester);
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Kafr Saad \u2022 Damietta'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await _settle(tester);
    // Panel closed, pill still expanded: the name is up twice again.
    expect(find.text('Manshiyat El-Sheikh'), findsNWidgets(2));
    await tester.tap(find.bySemanticsLabel('Hide location').first);
    await _settle(tester);
    // Folded at once: the chip alone shows the name.
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
  });

  testWidgets('confident area: chip shows the village, no confirm card', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // The chip always shows the village name; no confirm card for a
    // confident area.
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsNothing);
    await tester.tap(find.byIcon(Icons.location_on_rounded));
    await _settle(tester);
    // Expanded: the pill repeats the name. Still no confirm card.
    expect(find.text('Manshiyat El-Sheikh'), findsNWidgets(2));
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

    await tester.tap(find.byIcon(Icons.search_rounded));
    await _settle(tester);
    expect(find.text('Restaurants near you'), findsOneWidget);
    expect(find.text('Supermarkets'), findsOneWidget);
    expect(find.text('Fruit & veg'), findsOneWidget);
    // The card stays under the search.
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsOneWidget);

    await tester.tap(find.byTooltip('Close search'));
    await _settle(tester);
    await tester.tap(find.byIcon(Icons.location_on_rounded));
    await _settle(tester);
    // The pill's name is the last match: chip first, pill second.
    await tester.tap(find.text('Manshiyat El-Sheikh').last);
    await _settle(tester);
    expect(find.text('Kafr Saad \u2022 Damietta'), findsOneWidget);
    expect(find.text('Choose another area'), findsOneWidget);
    expect(find.text('Restaurants near you'), findsNothing);
    // The card folds into the panel: the question appears once, in the panel.
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsOneWidget);
  });

  testWidgets('at 2x text the confirm question wraps in full', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 900),
          textScaler: TextScaler.linear(2),
        ),
        child: _app(doubtful: true, locale: 'ar'),
      ),
    );
    await _settle(tester);
    final q = find.text('هل أنت في منشية الشيخ عبد الرحمن؟');
    expect(q, findsOneWidget);
    final box = tester.renderObject<RenderParagraph>(q);
    expect(box.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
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
    await tester.tap(find.byIcon(Icons.search_rounded));
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  for (final loc in ['ar', 'en']) {
    testWidgets('menu and bell mirror with text direction ($loc)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(doubtful: false, locale: loc));
      await _settle(tester);
      final menu = tester.getCenter(find.byIcon(AppIcons.navDrawer));
      final bell = tester.getCenter(find.byIcon(Icons.notifications_outlined));
      if (loc == 'ar') {
        // RTL: menu on the right, bell on the left (D-1206-06).
        expect(menu.dx, greaterThan(180));
        expect(bell.dx, lessThan(180));
      } else {
        // LTR mirrors it: menu on the left, bell on the right.
        expect(menu.dx, lessThan(180));
        expect(bell.dx, greaterThan(180));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the full-bleed hero shows the approved hero asset', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    final images = tester.widgetList<Image>(find.byType(Image));
    final assets = images
        .map((i) => i.image)
        .whereType<AssetImage>()
        .map((a) => a.assetName);
    expect(assets, contains(HomeGlass.heroLightAsset));
    expect(tester.takeException(), isNull);
  });
}
