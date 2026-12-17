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
/// the menu sits at the start edge and the pin + bell + search at the end
/// edge, so Arabic (RTL) puts the menu on the right and the bell on the
/// left, and English mirrors it. The location pin beside the bell
/// (alternative B, Founder approval 2026-12-17) carries the area name
/// only as its screen-reader label; the name appears as text once in the
/// expanded pill, and a second time as the panel title. So the
/// exact-name text count is 0 collapsed, 1 expanded, 2 with the panel
/// open — count the names, not the pin state.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('menu, pin and bell hit areas are 44x44 inside the header row', (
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
    // The pin is the search button's twin: a full 44dp circle, and its
    // screen-reader label is the area name (as the old chip's was).
    final pin = find.byIcon(Icons.location_on_rounded);
    expect(pin, findsOneWidget);
    expect(tester.getSize(pin), const Size(24, 24));
    expect(find.bySemanticsLabel('Manshiyat El-Sheikh'), findsOneWidget);
    expect(find.byTooltip('Show my location'), findsOneWidget);
    await tester.tap(pin);
    await _settle(tester);
    expect(find.byTooltip('Hide location'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('first auto-detected fix opens the bubble once, then it folds '
      'after 7 s and stays collapsed', (tester) async {
    await tester.pumpWidget(_app(doubtful: false, autoDetected: true));
    await _settle(tester);
    // Open: the expanded pill shows the name once.
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
    // Folded: the pill is gone; the pin keeps the name as its
    // screen-reader label only.
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
    expect(find.bySemanticsLabel('Manshiyat El-Sheikh'), findsOneWidget);
    // A rebuild does not open it again.
    await tester.pumpWidget(_app(doubtful: false, autoDetected: true));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
  });

  testWidgets('a saved (not auto-detected) area never opens by itself', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // The expanded pill (and its collapse control) never appears on its
    // own; the pin's label still names the saved area.
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
    expect(find.bySemanticsLabel('Manshiyat El-Sheikh'), findsOneWidget);
    expect(find.bySemanticsLabel('Hide location'), findsNothing);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsNothing);
  });

  testWidgets('the panel pauses the 7 s timer; the collapse icon '
      'folds the bubble at once', (tester) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // Collapsed: no name text anywhere.
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
    await tester.tap(find.byIcon(Icons.location_on_rounded));
    await _settle(tester);
    // Expanded: the pill shows the name.
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    // Tapping the pill's name opens the panel (timer paused while it is
    // up).
    await tester.tap(find.text('Manshiyat El-Sheikh'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Kafr Saad \u2022 Damietta'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await _settle(tester);
    // Panel closed, pill still expanded: the name is up once again.
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Hide location').first);
    await _settle(tester);
    // Folded at once: the name text is gone.
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
  });

  testWidgets('confident area: pin opens the pill, no confirm card', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // No confirm card for a confident area, and no name text until the
    // pin is tapped.
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
    expect(find.text('Are you in Manshiyat El-Sheikh?'), findsNothing);
    await tester.tap(find.byIcon(Icons.location_on_rounded));
    await _settle(tester);
    // Expanded: the pill shows the name. Still no confirm card.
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
    // The pill's name is the only name text on screen.
    await tester.tap(find.text('Manshiyat El-Sheikh'));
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
    testWidgets('menu, pin and bell mirror with text direction ($loc)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(doubtful: false, locale: loc));
      await _settle(tester);
      final menu = tester.getCenter(find.byIcon(AppIcons.navDrawer));
      final bell = tester.getCenter(find.byIcon(Icons.notifications_outlined));
      final pin = tester.getCenter(find.byIcon(Icons.location_on_rounded));
      final search = tester.getCenter(find.byIcon(Icons.search_rounded));
      if (loc == 'ar') {
        // RTL: menu on the right, bell on the left (D-1206-06), the pin
        // inward of the bell, search under the bell.
        expect(menu.dx, greaterThan(180));
        expect(bell.dx, lessThan(180));
        expect(pin.dx, greaterThan(bell.dx));
        expect(pin.dx, lessThan(180));
        expect(search.dx, bell.dx);
      } else {
        // LTR mirrors it: menu on the left, bell on the right, the pin
        // inward of the bell, search under the bell.
        expect(menu.dx, lessThan(180));
        expect(bell.dx, greaterThan(180));
        expect(pin.dx, lessThan(bell.dx));
        expect(pin.dx, greaterThan(180));
        expect(search.dx, bell.dx);
      }
      // Pin centre is 86dp from the end edge: 12 padding + 44 bell hit
      // area + 8 gap + 22 half-pin.
      final fromEnd = loc == 'ar' ? pin.dx : 360 - pin.dx;
      expect(fromEnd, 86);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the hero is 52dp shorter than the chip layout', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // Spacer = heroH + 4. With a 47dp status bar the pin layout gives
    // heroH = 47 + 4 + 44 + 4 + 44 + 12 = 155 (the chip layout gave
    // 207: the same rows plus its 8 + 44 chip band).
    final spacer = tester.getSize(
      find.byKey(const ValueKey('home-hero-spacer')),
    );
    expect(spacer.height, 159);
    expect(tester.takeException(), isNull);
  });

  for (final loc in ['ar', 'en']) {
    testWidgets('at 320dp the centred lockup is whole, not clipped ($loc)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(doubtful: false, locale: loc));
      await _settle(tester);
      final logo = find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName.startsWith(
              'assets/branding/logo_horizontal',
            ),
      );
      expect(logo, findsOneWidget);
      final logoRect = tester.getRect(logo);
      // Room for the lockup at 320dp: 320 - 24 padding - 44 menu - 44
      // pin - 8 gap - 44 bell = 156. The lockup renders at its natural
      // width (about 100dp at 36dp tall), inside that room, at full
      // height, overlapping neither neighbour.
      expect(logoRect.width, lessThanOrEqualTo(156));
      expect(logoRect.width, greaterThan(90));
      expect(logoRect.height, 36);
      final menuRect = tester.getRect(find.byType(FloatingMenuCircleButton));
      final pinRect = tester.getRect(find.byIcon(Icons.location_on_rounded));
      expect(logoRect.overlaps(menuRect), isFalse);
      expect(logoRect.overlaps(pinRect), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('at 320dp and 2x text the expanded pill wraps the full name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 900),
          textScaler: TextScaler.linear(2),
        ),
        child: _app(doubtful: false, locale: 'ar'),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byIcon(Icons.location_on_rounded));
    await _settle(tester);
    final name = find.text('منشية الشيخ عبد الرحمن');
    expect(name, findsOneWidget);
    // The branch-distinguishing word is never cut (#1764): the name
    // wraps inside the pill instead of ellipsizing.
    final box = tester.renderObject<RenderParagraph>(name);
    expect(box.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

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
