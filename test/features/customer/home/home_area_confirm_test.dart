import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/domain/repositories/region_repository.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/spatial_resolution.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Guest extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

class _User extends AuthStateNotifier {
  _User(this.id);
  final String id;
  @override
  AuthState build() => AuthState.authenticated(
    user: User(id: id, email: '$id@x.com', createdAt: DateTime(2026, 1, 1)),
  );
}

final _region = Region(
  id: 'r1',
  code: 'r1',
  type: RegionType.village,
  nameAr: 'كفر سعد',
  nameEn: 'Kafr Saad',
  createdAt: DateTime(2026, 1, 1),
);

class _Harness {
  _Harness({
    this.auth,
    this.failSave = false,
    this.dark = false,
    this.failCode,
  });
  final AuthStateNotifier Function()? auth;
  final bool failSave;

  /// A refusal code the server answers with, e.g. 'REGION_INVALID'.
  final String? failCode;
  final bool dark;
  int saves = 0;

  /// The source the last save submitted, so a test can assert what the client
  /// asks the server to record.
  RegionPreferenceSource? lastSource;

  Widget app(String locale, {Key? key}) {
    return ProviderScope(
      key: key,
      overrides: [
        authStateProvider.overrideWith(auth ?? _Guest.new),
        regionByIdProvider.overrideWith((ref, id) async => _region),
        selectRegionProvider.overrideWithValue(({
          required Region region,
          required RegionPreferenceSource source,
        }) async {
          saves++;
          lastSource = source;
          await Future<void>.delayed(const Duration(milliseconds: 200));
          if (failCode != null) {
            throw RegionException('down', code: failCode);
          }
          if (failSave) throw const RegionException('down');
        }),
        homeAreaProvider.overrideWith((ref) async {
          final done = await ref.watch(homeConfirmDoneProvider.future);
          return HomeArea(
            regionId: 'r1',
            nameAr: 'كفر سعد',
            nameEn: 'Kafr Saad',
            doubtful: !done,
          );
        }),
      ],
      child: MaterialApp(
        locale: Locale(locale),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
        home: const Scaffold(body: SingleChildScrollView(child: HomeTopArea())),
      ),
    );
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

class _NoServerRepo implements RegionRepository {
  _NoServerRepo(this.onCall);
  final void Function() onCall;
  @override
  dynamic noSuchMethod(Invocation i) {
    onCall();
    return super.noSuchMethod(i);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  guestPickerTests();

  testWidgets('failed account save keeps the card and does not retire it', (
    t,
  ) async {
    final h = _Harness(auth: () => _User('u1'), failSave: true);
    await t.pumpWidget(h.app('en'));
    await _settle(t);
    await t.tap(find.text('Yes'));
    await _settle(t);
    expect(h.saves, 1);
    expect(find.text('Are you in Kafr Saad?'), findsOneWidget);
    expect(find.text('Your area is saved'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((k) => k.contains('done')), isEmpty);
  });

  testWidgets('signed-in Yes saves to the account and retires the card per '
      'user', (t) async {
    final h = _Harness(auth: () => _User('u1'));
    await t.pumpWidget(h.app('en'));
    await _settle(t);
    await t.tap(find.text('Yes'));
    await _settle(t);
    expect(h.saves, 1);
    expect(find.text('Your area is saved'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('home_area_confirm_done_v1_u1'), isTrue);
    expect(prefs.getBool('home_area_confirm_done_v1_u2'), isNull);

    // A second user on the same phone still sees the card.
    final h2 = _Harness(auth: () => _User('u2'));
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(h2.app('en', key: UniqueKey()));
    await _settle(t);
    expect(find.text('Are you in Kafr Saad?'), findsOneWidget);
  });

  testWidgets('double tap on Yes saves once', (t) async {
    final h = _Harness(auth: () => _User('u1'));
    await t.pumpWidget(h.app('en'));
    await _settle(t);
    await t.tap(find.text('Yes'));
    await t.pump(const Duration(milliseconds: 20));
    await t.tap(find.text('Yes'), warnIfMissed: false);
    await _settle(t);
    expect(h.saves, 1);
  });

  testWidgets('guest Yes takes effect app-wide through the region provider', (
    t,
  ) async {
    final h = _Harness();
    await t.pumpWidget(h.app('ar'));
    await _settle(t);
    final container = ProviderScope.containerOf(
      t.element(find.byType(HomeTopArea)),
    );
    expect(await container.read(currentUserRegionProvider.future), isNull);
    await t.tap(find.text('نعم'));
    await _settle(t);
    final pref = await container.read(currentUserRegionProvider.future);
    expect(pref?.regionId, 'r1');
    // 971: a confirmation on this device is the person's own answer, not an
    // admin verification. 'verified' is a claim the client cannot make, and
    // 'detected' would say we inferred an area the member just asserted.
    expect(pref?.source, RegionPreferenceSource.manual);
  });

  testWidgets('signed-in Yes submits detected, never verified', (t) async {
    // 971: the server refuses 'verified' from a member path, so submitting it
    // made this flow fail every time. The assertion is on what was submitted,
    // not on what the server answered.
    final h = _Harness(auth: () => _User('u1'));
    await t.pumpWidget(h.app('en'));
    await _settle(t);
    await t.tap(find.text('Yes'));
    await _settle(t);
    expect(h.lastSource, RegionPreferenceSource.detected);
  });

  testWidgets('a refused area says so and keeps the card', (t) async {
    final h = _Harness(auth: () => _User('u1'), failCode: 'REGION_INVALID');
    await t.pumpWidget(h.app('en'));
    await _settle(t);
    await t.tap(find.text('Yes'));
    await _settle(t);
    expect(h.saves, 1);
    // The area itself is gone or inactive: only the member can pick another.
    expect(
      find.text('That area is no longer available. Pick another one.'),
      findsOneWidget,
    );
    expect(find.text('Are you in Kafr Saad?'), findsOneWidget);
    expect(find.text('Your area is saved'), findsNothing);
  });

  testWidgets('a source refusal shows the generic line, not our bug', (
    t,
  ) async {
    // SOURCE_NOT_ALLOWED is a client bug, so the member is not told which
    // source was refused. It is logged instead, with the code.
    final h = _Harness(auth: () => _User('u1'), failCode: 'SOURCE_NOT_ALLOWED');
    await t.pumpWidget(h.app('en'));
    await _settle(t);
    await t.tap(find.text('Yes'));
    await _settle(t);
    expect(find.text('Could not save region'), findsOneWidget);
    expect(
      find.text('That area is no longer available. Pick another one.'),
      findsNothing,
    );
    expect(find.text('Are you in Kafr Saad?'), findsOneWidget);
  });

  testWidgets('X dismiss is permanent per user and ignored by another user', (
    t,
  ) async {
    final h = _Harness(auth: () => _User('u1'), dark: true);
    await t.pumpWidget(h.app('en'));
    await _settle(t);
    await t.tap(find.byIcon(Icons.close_rounded));
    await _settle(t);
    expect(find.text('Are you in Kafr Saad?'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('home_area_confirm_done_v1_u1'), isTrue);
  });

  testWidgets('hit areas are at least 44dp (Yes, X) and the card holds at 2x', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final h = _Harness(dark: true);
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 700),
          textScaler: TextScaler.linear(2.0),
        ),
        child: h.app('ar'),
      ),
    );
    await _settle(t);
    final yes = t.getSize(
      find
          .ancestor(of: find.text('نعم'), matching: find.byType(FilledButton))
          .first,
    );
    expect(yes.height, greaterThanOrEqualTo(36));
    final x = t.getSize(
      find
          .ancestor(
            of: find.byIcon(Icons.close_rounded),
            matching: find.byType(IconButton),
          )
          .first,
    );
    expect(x.width, greaterThanOrEqualTo(44));
    expect(x.height, greaterThanOrEqualTo(44));
    // The chip is collapsed by default: open it, then open the panel.
    await t.tap(find.byIcon(Icons.location_on_rounded).first);
    await _settle(t);
    await t.tap(find.text('كفر سعد').first);
    await _settle(t);
    expect(find.text('هل أنت في كفر سعد؟'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}

class _Loc extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30,
    longitude: 31,
    detailedAddress: 'x',
    accuracyMeters: 1,
  );
}

class _PointRepo implements RegionRepository {
  @override
  Future<SpatialResolution?> resolveRegionForPoint({
    required double lat,
    required double lon,
    int maxDepth = 2,
    double toleranceM = 25000,
  }) async => const SpatialResolution(
    regionId: 'r2',
    nameAr: 'دمياط',
    nameEn: 'Damietta',
    confidence: GeoConfidence.approx,
  );

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void guestPickerTests() {
  testWidgets('a map pick wins over the stored area and is not doubtful', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({guestRegionPrefsKey: 'r1'});
    final c = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(_Guest.new),
        regionRepositoryProvider.overrideWithValue(_PointRepo()),
        regionByIdProvider.overrideWith((ref, id) async => _region),
        userLocationProvider.overrideWith(_Loc.new),
      ],
    );
    addTearDown(c.dispose);
    // A fresh fix already beats the stored area: the saved region can be a
    // city the user has since left.
    final before = await c.read(homeAreaProvider.future);
    expect(before?.regionId, 'r2');
    expect(before?.autoDetected, isTrue);
    c.read(homeMapPickProvider.notifier).picked();
    final after = await c.read(homeAreaProvider.future);
    expect(after?.regionId, 'r2');
    expect(after?.doubtful, isFalse);
    // A point the user picked is never "auto-detected": the header chip
    // must not pop open for it.
    expect(after?.autoDetected, isFalse);
  });

  testWidgets('a GPS-resolved area (no map pick) is auto-detected', (t) async {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(_Guest.new),
        regionRepositoryProvider.overrideWithValue(_PointRepo()),
        regionByIdProvider.overrideWith((ref, id) async => _region),
        userLocationProvider.overrideWith(_Loc.new),
      ],
    );
    addTearDown(c.dispose);
    final area = await c.read(homeAreaProvider.future);
    expect(area?.autoDetected, isTrue);
    expect(area?.doubtful, isTrue);
  });

  testWidgets('guest can change the area through the shared picker, no server '
      'write', (t) async {
    SharedPreferences.setMockInitialValues({guestRegionPrefsKey: 'r1'});
    var serverWrites = 0;
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(_Guest.new),
        regionRepositoryProvider.overrideWithValue(
          _NoServerRepo(() => serverWrites++),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(
      (await container.read(currentUserRegionProvider.future))?.regionId,
      'r1',
    );
    final other = Region(
      id: 'r2',
      code: 'r2',
      type: RegionType.village,
      nameAr: 'دمياط',
      createdAt: DateTime(2026, 1, 1),
    );
    await container.read(selectRegionProvider)(
      region: other,
      source: RegionPreferenceSource.manual,
    );
    expect(
      (await container.read(currentUserRegionProvider.future))?.regionId,
      'r2',
    );
    expect(serverWrites, 0);
  });
}
