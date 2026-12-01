import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/repositories/service_booking_repository.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_providers_page.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRepo extends Mock implements ServiceBookingRepository {}

class _Loc extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async =>
      const UserLocation(latitude: 30, longitude: 31, detailedAddress: 'x');
}

/// dLat in degrees of latitude from the test origin (1 degree is about
/// 111 km); null means the provider was saved without coordinates.
ServiceProvider _p(String id, double? dLat, {String? city}) => ServiceProvider(
  id: id,
  userId: 'u$id',
  name: 'Provider $id',
  categoryType: ServiceCategoryType.plumbing,
  rating: 4.5,
  ratingCount: 10,
  isAvailable: true,
  city: city,
  latitude: dLat == null ? null : 30 + dLat,
  longitude: dLat == null ? null : 31,
  createdAt: DateTime(2026),
);

Future<void> _pump(
  WidgetTester tester,
  List<ServiceProvider> providers, {
  double radius = 15,
}) async {
  final repo = _MockRepo();
  when(
    () => repo.getProviders(
      categoryType: any(named: 'categoryType'),
      city: any(named: 'city'),
    ),
  ).thenAnswer((_) async => providers);
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        serviceBookingRepositoryProvider.overrideWithValue(repo),
        userLocationProvider.overrideWith(_Loc.new),
        discoveryRadiusKmProvider.overrideWith((ref) async => radius),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ServiceProvidersPage(),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  testWidgets('strict radius: only providers inside it, even when that is '
      'fewer than three, with real distances and no widening', (tester) async {
    await _pump(tester, [
      _p('a', 0.01), // 1.1 km
      _p('b', 0.02), // 2.2 km
      _p('far', 0.3), // 33 km
    ]);
    expect(find.text('Provider a'), findsOneWidget);
    expect(find.text('1.1 km'), findsOneWidget);
    expect(find.text('Provider b'), findsOneWidget);
    expect(find.text('Provider far'), findsNothing);
  });

  testWidgets('tapping a smaller radius pill narrows strictly, never widens', (
    tester,
  ) async {
    await _pump(tester, [
      _p('a', 0.01), // 1.1 km
      _p('b', 0.02), // 2.2 km
      _p('c', 0.05), // 5.6 km
    ]);
    await tester.tap(find.text('5 km'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Provider a'), findsOneWidget);
    expect(find.text('Provider b'), findsOneWidget);
    expect(find.text('Provider c'), findsNothing);
  });

  testWidgets('the platform radius is used by default and offered as a pill', (
    tester,
  ) async {
    await _pump(tester, [
      _p('a', 0.01),
      _p('b', 0.02),
      _p('d', 0.3), // 33 km, inside a 40 km radius
    ], radius: 40);
    expect(find.text('Provider d'), findsOneWidget);
    expect(find.text('40 km'), findsOneWidget);
  });

  testWidgets('a city pill narrows the list, including places with no '
      'coordinates in that city', (tester) async {
    await _pump(tester, [
      _p('a', 0.01, city: 'Cairo'),
      _p('b', 0.02, city: 'Giza'),
      _p('c', null, city: 'Cairo'),
      _p('d', 0.05, city: 'Giza'),
    ]);
    expect(find.text('Provider c'), findsOneWidget);
    await tester.tap(find.text('Giza'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Provider b'), findsOneWidget);
    expect(find.text('Provider d'), findsOneWidget);
    expect(find.text('Provider a'), findsNothing);
    expect(find.text('Provider c'), findsNothing);
  });
}
