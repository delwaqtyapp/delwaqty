import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/app_icons.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  String shown(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('home-search-current')).last)
      .data!;

  testWidgets('search is an icon; its popup rotates the examples', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    expect(find.text('Search'), findsNothing);
    await tester.tap(find.byIcon(Icons.search_rounded));
    await _settle(tester);
    // Previous and next examples show faded around the current one.
    expect(find.text('Pizza'), findsOneWidget);
    expect(find.text('Koshari'), findsOneWidget);
    expect(find.text('Burger'), findsOneWidget);
    final seen = <String>[shown(tester)];
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 2600));
      await tester.pump(const Duration(milliseconds: 400));
      seen.add(shown(tester));
    }
    // One example per tick, wrapping after three.
    expect(seen, ['Pizza', 'Burger', 'Koshari', 'Pizza', 'Burger']);
    await tester.tap(find.byTooltip('Close search'));
    await _settle(tester);
  });

  testWidgets('the rotation stops while the field has text', (tester) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    await tester.tap(find.byIcon(Icons.search_rounded));
    await _settle(tester);
    expect(shown(tester), 'Pizza');
    await tester.enterText(find.byType(TextField), 'x');
    await tester.pump(const Duration(milliseconds: 5300));
    await tester.enterText(find.byType(TextField), '');
    await _settle(tester);
    expect(shown(tester), 'Pizza');
  });

  testWidgets('the rotation does not run under reduced motion', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: _app(doubtful: false),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byIcon(Icons.search_rounded));
    await _settle(tester);
    expect(shown(tester), 'Pizza');
    await tester.pump(const Duration(milliseconds: 5300));
    expect(shown(tester), 'Pizza');
  });

  testWidgets('first auto-detected fix opens the chip once, then it folds '
      'after 7 s and stays collapsed', (tester) async {
    await tester.pumpWidget(_app(doubtful: false, autoDetected: true));
    await _settle(tester);
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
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
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
  });

  testWidgets('touching the chip restarts the 7 s timer; the collapse icon '
      'folds it at once', (tester) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    await tester.tap(find.byIcon(Icons.location_on_rounded));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 5));
    // Tapping the name opens the panel (timer paused while it is up).
    await tester.tap(find.text('Manshiyat El-Sheikh'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Kafr Saad \u2022 Damietta'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await _settle(tester);
    expect(find.text('Manshiyat El-Sheikh'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Hide location').first);
    await _settle(tester);
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
  });

  testWidgets('confident area: chip shows the village, no confirm card', (
    tester,
  ) async {
    await tester.pumpWidget(_app(doubtful: false));
    await _settle(tester);
    // Collapsed by default: icons only.
    expect(find.text('Manshiyat El-Sheikh'), findsNothing);
    await tester.tap(find.byIcon(Icons.location_on_rounded));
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
