import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_profile.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_route_plan_page.dart';
import 'package:delwaqty/features/driver/presentation/providers/route_plan_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

/// Screenshots of the real route screen, rendered from the built widget at
/// 320dp in both themes and at text scale 1 and 2.
///
/// These are goldens on purpose: the glass pass has to be checked as pixels,
/// not as a description, and the states that break first are the ones with a
/// banner (stale, offline) and the stop with no location. The map itself is
/// blank here because widget tests have no network; everything else - wash,
/// glass, pins, chips, summary strip, banners - is the real build.
class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: 'd1',
      email: 'driver@example.com',
      createdAt: DateTime(2026, 1, 1),
    ),
  );
}

List<DeliveryOrder> _run({bool withUnlocated = false}) => [
  DeliveryOrder(
    id: 'o1',
    serviceType: 'food_delivery',
    pickupLatitude: 30.0455,
    pickupLongitude: 31.2345,
    dropoffLatitude: 30.0525,
    dropoffLongitude: 31.2415,
    dropoffAddress: 'شارع النيل، ميت عقبة',
    status: 'matched',
    recipientName: 'أحمد سيد',
    recipientPhone: '+201000000001',
  ),
  DeliveryOrder(
    id: 'o2',
    serviceType: 'food_delivery',
    pickupLatitude: 30.0455,
    pickupLongitude: 31.2345,
    dropoffLatitude: 30.0395,
    dropoffLongitude: 31.2285,
    dropoffAddress: 'حي الشرّق، بجوار الصيدلية',
    status: 'matched',
    recipientName: 'منى علي',
    recipientPhone: '+201000000002',
  ),
  DeliveryOrder(
    id: 'o3',
    serviceType: 'food_delivery',
    pickupLatitude: 30.0455,
    pickupLongitude: 31.2345,
    dropoffLatitude: withUnlocated ? 0 : 30.0585,
    dropoffLongitude: withUnlocated ? 0 : 31.2495,
    dropoffAddress: withUnlocated
        ? 'العنوان مش واضح، اتصل بالعميل'
        : 'شارع البحر',
    status: 'matched',
    recipientName: withUnlocated ? 'هدى فتحي' : 'خالد محمود',
    recipientPhone: '+201000000003',
  ),
];

void main() {
  setUpAll(() async {
    // flutter_map's on-disk tile cache asks path_provider for a directory;
    // there is no plugin host in a widget test, so answer the channel here.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => Directory.systemTemp.path,
        );
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final font = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-400.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-700.ttf'));
    await font.load();
  });

  Future<void> pumpRoute(
    WidgetTester tester, {
    required double scale,
    required bool dark,
    List<Override> overrides = const [],
    double height = 1500,
  }) async {
    // 320dp wide as the keeper asks, tall enough that the whole screen is in
    // the shot rather than clipped at the fold. The gesture tests ask for a
    // phone-sized viewport instead, so the list can actually scroll.
    tester.view.physicalSize = Size(320, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          driverProfileProvider.overrideWith(
            (ref, id) async => DriverProfile(
              id: 'dr1',
              userId: 'd1',
              createdAt: DateTime(2026, 1, 1),
            ),
          ),
          driverLivePositionProvider.overrideWith((ref, id) => null),
          ...overrides,
        ],
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: dark
                ? AppTheme.darkTheme(fontFamily: 'Cairo')
                : AppTheme.lightTheme(fontFamily: 'Cairo'),
            home: const DriverRoutePlanPage(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    // flutter_map applies its first camera fit during layout, so one more
    // frame is what puts the whole run inside the frame we screenshot.
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> shot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(DriverRoutePlanPage),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  final normal = captainActiveDeliveriesProvider.overrideWith(
    (ref, id) => Stream<List<DeliveryOrder>>.value(_run()),
  );
  final unlocated = captainActiveDeliveriesProvider.overrideWith(
    (ref, id) => Stream<List<DeliveryOrder>>.value(_run(withUnlocated: true)),
  );
  final stale = captainActiveDeliveriesProvider.overrideWith((ref, id) async* {
    yield _run();
    throw StateError('poll failed');
  });
  // The read fails with nothing cached: no run, no map, no stop list.
  final offlineEmpty = captainActiveDeliveriesProvider.overrideWith(
    (ref, id) => Stream<List<DeliveryOrder>>.error(StateError('poll failed')),
  );
  testWidgets('normal, light, scale 1', (tester) async {
    await pumpRoute(tester, scale: 1, dark: false, overrides: [normal]);
    // The summary strip shows the unit on its own line, not glued to the
    // number: both strings exist as separate widgets.
    expect(find.text('كم'), findsWidgets);
    await shot(tester, 'route_normal_light_s1');
  });

  testWidgets('normal, light, scale 2', (tester) async {
    await pumpRoute(tester, scale: 2, dark: false, overrides: [normal]);
    await shot(tester, 'route_normal_light_s2');
  });

  testWidgets('stale run, light, scale 2', (tester) async {
    await pumpRoute(tester, scale: 2, dark: false, overrides: [stale]);
    expect(find.textContaining('مش محدّثة'), findsWidgets);
    await shot(tester, 'route_stale_light_s2');
  });

  testWidgets('stale run, light, scale 1', (tester) async {
    await pumpRoute(tester, scale: 1, dark: false, overrides: [stale]);
    await shot(tester, 'route_stale_light_s1');
  });

  testWidgets('stale run, dark, scale 2', (tester) async {
    await pumpRoute(tester, scale: 2, dark: true, overrides: [stale]);
    await shot(tester, 'route_stale_dark_s2');
  });

  testWidgets('offline with nothing cached, light, scale 2', (tester) async {
    await pumpRoute(tester, scale: 2, dark: false, overrides: [offlineEmpty]);
    expect(find.textContaining('مفيش نت'), findsWidgets);
    // A captain who has orders must never be told he has none just because
    // the read failed.
    expect(find.textContaining('مفيش طلبات'), findsNothing);
    await shot(tester, 'route_offline_light_s2');
    // The retry is present and tappable at this scale. Tapped after the shot
    // so the screenshot shows the state, not the reload it triggers.
    final retry = find.ancestor(
      of: find.text('حاول تاني'),
      matching: find.byType(InkWell),
    );
    expect(retry, findsOneWidget);
    // Every tap target stays at least 48dp even at scale 2.
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(47.5));
    await tester.tap(retry);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline with nothing cached, light, scale 1', (tester) async {
    await pumpRoute(tester, scale: 1, dark: false, overrides: [offlineEmpty]);
    await shot(tester, 'route_offline_light_s1');
  });

  testWidgets('offline with nothing cached, dark, scale 2', (tester) async {
    await pumpRoute(tester, scale: 2, dark: true, overrides: [offlineEmpty]);
    await shot(tester, 'route_offline_dark_s2');
  });

  testWidgets('offline with nothing cached, dark, scale 1', (tester) async {
    await pumpRoute(tester, scale: 1, dark: true, overrides: [offlineEmpty]);
    await shot(tester, 'route_offline_dark_s1');
  });

  testWidgets('stop with no location, light, scale 1', (tester) async {
    await pumpRoute(tester, scale: 1, dark: false, overrides: [unlocated]);
    expect(find.text('بدون موقع'), findsWidgets);
    await shot(tester, 'route_nolocation_light_s1');
  });

  testWidgets('stop with no location, light, scale 2', (tester) async {
    await pumpRoute(tester, scale: 2, dark: false, overrides: [unlocated]);
    await shot(tester, 'route_nolocation_light_s2');
  });

  testWidgets('stop with no location, dark, scale 2', (tester) async {
    await pumpRoute(tester, scale: 2, dark: true, overrides: [unlocated]);
    await shot(tester, 'route_nolocation_dark_s2');
  });

  testWidgets('normal, dark, scale 1', (tester) async {
    await pumpRoute(tester, scale: 1, dark: true, overrides: [normal]);
    await shot(tester, 'route_normal_dark_s1');
  });

  testWidgets('normal, dark, scale 2', (tester) async {
    await pumpRoute(tester, scale: 2, dark: true, overrides: [normal]);
    await shot(tester, 'route_normal_dark_s2');
  });

  // The keeper's question, answered by the widget tree instead of by prose:
  // a finger on the map pans the map, and pull-to-refresh does not fire from
  // that drag. It still fires from a drag on the list below the map.
  testWidgets('a drag on the map pans the map and not the page', (
    tester,
  ) async {
    var reads = 0;
    final counted = captainActiveDeliveriesProvider.overrideWith((ref, id) {
      reads++;
      return Stream<List<DeliveryOrder>>.value(_run());
    });
    await pumpRoute(
      tester,
      scale: 1,
      dark: false,
      height: 640,
      overrides: [counted],
    );
    expect(reads, 1);
    final camera = () => MapCamera.of(tester.element(find.byType(TileLayer)));
    final before = camera().center;
    final list = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    await tester.drag(find.byType(FlutterMap), const Offset(0, -160));
    await tester.pump(const Duration(milliseconds: 400));
    expect(camera().center, isNot(before), reason: 'the map pans');
    expect(list.pixels, 0, reason: 'the page stays put');
    expect(reads, 1, reason: 'no refresh from a map drag');
  });

  testWidgets('pull-to-refresh still fires from a drag on the list', (
    tester,
  ) async {
    var reads = 0;
    final counted = captainActiveDeliveriesProvider.overrideWith((ref, id) {
      reads++;
      return Stream<List<DeliveryOrder>>.value(_run());
    });
    await pumpRoute(
      tester,
      scale: 1,
      dark: false,
      height: 640,
      overrides: [counted],
    );
    expect(reads, 1);
    await tester.dragFrom(const Offset(160, 600), const Offset(0, 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    expect(reads, greaterThan(1), reason: 'the pull refreshes the run');
  });
}
