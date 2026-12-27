import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:delwaqty/core/theme/theme_mode_provider.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/domain/enums/verification_status.dart';
import 'package:delwaqty/domain/repositories/profile_repository.dart';
import 'package:delwaqty/domain/usecases/profile/profile_usecases.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/profile/presentation/pages/profile_page.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/language_page.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/settings_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/shared/widgets/appearance_segmented.dart';

import '../../../../helpers/golden_harness.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

final _user = User(
  id: 'u1',
  email: 'customer@example.com',
  fullName: 'Test Customer',
  username: 'customer',
  phone: '01000000000',
  verificationStatus: VerificationStatus.approved,
  createdAt: DateTime(2024),
);

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(user: _user);
}

Widget _buildTestApp(
  ProfileRepository repo,
  SharedPreferencesService prefs, {
  Widget home = const ProfilePage(),
  Locale locale = const Locale('en'),
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: [
      profileRepositoryProvider.overrideWithValue(repo),
      sharedPreferencesProvider.overrideWithValue(prefs),
      authStateProvider.overrideWith(_FakeAuthNotifier.new),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      theme: locale.languageCode == 'ar'
          ? AppTheme.lightTheme(fontFamily: 'Cairo')
          : null,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ),
  );
}

Widget _buildTestAppWithBottomNav(
  ProfileRepository repo,
  SharedPreferencesService prefs,
) {
  const navHeight = 72.0;
  return ProviderScope(
    overrides: [
      profileRepositoryProvider.overrideWithValue(repo),
      sharedPreferencesProvider.overrideWithValue(prefs),
      authStateProvider.overrideWith(_FakeAuthNotifier.new),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('en'),
      home: Scaffold(
        extendBody: true,
        body: ProfilePage(),
        bottomNavigationBar: SizedBox(height: navHeight),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    final font = FontLoader('Cairo')
      ..addFont(rootBundle.load('fonts/Cairo-400.ttf'))
      ..addFont(rootBundle.load('fonts/Cairo-700.ttf'));
    await font.load();
  });

  late _MockProfileRepository mockRepo;
  late SharedPreferencesService prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = SharedPreferencesService(await SharedPreferences.getInstance());
    mockRepo = _MockProfileRepository();
    when(() => mockRepo.watchProfile(any()))
        .thenAnswer((_) => Stream.value(_user));
  });

  void Function(FlutterErrorDetails)? ignoreVisualAssertions(
    void Function(FlutterErrorDetails)? original,
  ) {
    return (FlutterErrorDetails details) {
      final message = details.exception.toString();
      if (message.contains('ListTile') &&
          message.contains('ink splashes may be invisible')) {
        return;
      }
      original?.call(details);
    };
  }

  for (final textScale in [1.0, 2.0]) {
    testWidgets(
      '320dp ${textScale}x Arabic keeps the phone above the wallet card',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const phone = '01000000055';
        final profileUser = _user.copyWith(
          fullName: 'محمد أحمد عبدالله السيد',
          phone: phone,
        );
        when(() => mockRepo.watchProfile(any()))
            .thenAnswer((_) => Stream.value(profileUser));

        await tester.pumpWidget(
          _buildTestApp(
            mockRepo,
            prefs,
            locale: const Locale('ar'),
            textScale: textScale,
          ),
        );
        await tester.pumpAndSettle();

        final phoneFinder = find.text(phone);
        final walletFinder = find
            .ancestor(
              of: find.text('المحفظة').first,
              matching: find.byType(PremiumCard),
            )
            .first;
        expect(phoneFinder, findsOneWidget);
        expect(walletFinder, findsOneWidget);
        expect(
          tester.getRect(phoneFinder).bottom,
          lessThanOrEqualTo(tester.getRect(walletFinder).top),
        );
        expectEveryGlyphHasALoadedFont(
          tester,
          loadedFamilies: {'Cairo', 'MaterialIcons'},
        );
        await expectLater(
          find.byType(ProfilePage),
          matchesGoldenFile(
            'goldens/profile_header_320_scale${textScale == 1.0 ? 10 : 20}.png',
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('saves edited profile fields without crashing', (tester) async {
    final oldHandler = FlutterError.onError;
    FlutterError.onError = ignoreVisualAssertions(oldHandler);
    addTearDown(() => FlutterError.onError = oldHandler);

    when(
      () => mockRepo.updateProfile(
        userId: any(named: 'userId'),
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => _user);

    await tester.pumpWidget(_buildTestApp(mockRepo, prefs));
    await tester.pump(const Duration(milliseconds: 800));

    await tester.tap(find.text('Test Customer'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Save Changes'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'Updated Name');
    await tester.pump();

    await tester.ensureVisible(find.text('Save Changes'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Save Changes'));
    await tester.pump(const Duration(milliseconds: 400));

    verify(
      () => mockRepo.updateProfile(
        userId: 'u1',
        data: any(named: 'data'),
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clearing username leaves the unchanged phone untouched', (
    tester,
  ) async {
    final oldHandler = FlutterError.onError;
    FlutterError.onError = ignoreVisualAssertions(oldHandler);
    addTearDown(() => FlutterError.onError = oldHandler);

    when(
      () => mockRepo.updateProfile(
        userId: any(named: 'userId'),
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => _user);

    await tester.pumpWidget(_buildTestApp(mockRepo, prefs));
    await tester.pump(const Duration(milliseconds: 800));

    await tester.tap(find.text('Test Customer'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(find.byType(TextField).at(0), 'Only Name');
    await tester.enterText(find.byType(TextField).at(1), '');
    final phone = tester.widget<TextField>(find.byType(TextField).at(2));
    expect(phone.readOnly, isFalse);
    expect(phone.controller!.text, '01000000000');
    await tester.pump();

    await tester.ensureVisible(find.text('Save Changes'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Save Changes'));
    await tester.pump(const Duration(milliseconds: 400));

    verify(
      () => mockRepo.updateProfile(
        userId: 'u1',
        data: {'full_name': 'Only Name', 'username': null},
      ),
    ).called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing the phone saves it through set_contact_phone', (
    tester,
  ) async {
    final oldHandler = FlutterError.onError;
    FlutterError.onError = ignoreVisualAssertions(oldHandler);
    addTearDown(() => FlutterError.onError = oldHandler);

    when(
      () => mockRepo.updateProfile(
        userId: any(named: 'userId'),
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => _user);
    when(
      () => mockRepo.setContactPhone(
        userId: any(named: 'userId'),
        phone: any(named: 'phone'),
      ),
    ).thenAnswer((_) async => _user);

    await tester.pumpWidget(_buildTestApp(mockRepo, prefs));
    await tester.pump(const Duration(milliseconds: 800));

    await tester.tap(find.text('Test Customer'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(find.byType(TextField).at(2), '01011112222');
    await tester.pump();

    await tester.ensureVisible(find.text('Save Changes'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Save Changes'));
    await tester.pump(const Duration(milliseconds: 400));

    verify(() => mockRepo.setContactPhone(userId: 'u1', phone: '01011112222'))
        .called(1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'logout button stays above the bottom navigation bar when scrolled to the end',
    (tester) async {
      final oldHandler = FlutterError.onError;
      FlutterError.onError = ignoreVisualAssertions(oldHandler);
      addTearDown(() => FlutterError.onError = oldHandler);

      tester.view.physicalSize = const Size(800, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildTestAppWithBottomNav(mockRepo, prefs));
      await tester.pump(const Duration(milliseconds: 800));

      const navHeight = 72.0;
      final navTop =
          tester.view.physicalSize.height / tester.view.devicePixelRatio -
          navHeight;

      final sliverPadding = tester.widget<SliverPadding>(
        find.byType(SliverPadding).first,
      );
      final bottomPadding = (sliverPadding.padding as EdgeInsets).bottom;
      expect(bottomPadding, greaterThanOrEqualTo(kFloatingNavClearance));

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -3000),
        3000,
      );
      await tester.pumpAndSettle();

      final logoutRect = tester.getBottomRight(find.text('Logout'));
      expect(logoutRect.dy, lessThan(navTop));
    },
  );

  testWidgets('appearance segmented control switches the active theme mode', (
    tester,
  ) async {
    final oldHandler = FlutterError.onError;
    FlutterError.onError = ignoreVisualAssertions(oldHandler);
    addTearDown(() => FlutterError.onError = oldHandler);

    await tester.pumpWidget(
      _buildTestApp(mockRepo, prefs, home: const SettingsPage()),
    );
    await tester.pump(const Duration(milliseconds: 800));

    // No saved theme mode -> provider defaults to light; the subtitle shows the
    // current mode in addition to the matching segment label.
    expect(find.text('Light Mode'), findsOneWidget);
    expect(find.text('Dark Mode'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);

    await tester.ensureVisible(find.text('Theme'));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(
      find.descendant(
        of: find.byType(AppearanceSegmented<ThemeMode>),
        matching: find.text('Dark Mode'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Dark Mode'), findsOneWidget);
    expect(find.text('Light Mode'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );
    expect(container.read(themeModeProvider), ThemeMode.dark);
    await tester.pumpAndSettle();
  });

  testWidgets('settings page lists account, app and support sections', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _buildTestApp(mockRepo, prefs, home: const SettingsPage()),
    );
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('App'), findsOneWidget);
    expect(find.text('Support'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
  });

  testWidgets('language page applies the chosen locale immediately', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildTestApp(mockRepo, prefs, home: const LanguagePage()),
    );
    await tester.pump(const Duration(milliseconds: 800));
    // Phone-language option first, then every supported language; there
    // is no Apply step — a tap applies at once.
    expect(
      find.byKey(const ValueKey<String>('language-picker-phone')),
      findsOneWidget,
    );
    expect(find.text('Apply'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('language-picker-ar')));
    await tester.pump(const Duration(milliseconds: 400));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LanguagePage)),
    );
    final selection = container.read(localeSelectionProvider);
    expect(selection.locale, const Locale('ar'));
    expect(selection.isManual, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('header does not overflow at large text scale', (tester) async {
    final oldHandler = FlutterError.onError;
    FlutterError.onError = ignoreVisualAssertions(oldHandler);
    addTearDown(() => FlutterError.onError = oldHandler);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_buildTestApp(mockRepo, prefs));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('Test Customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
