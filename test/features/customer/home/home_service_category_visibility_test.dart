import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/pages/home_page.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/presentation/campaign_providers.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/data/repositories/cached_service_booking_repository.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _FakeLocationNotifier extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => null;
}

class _MockCachedServiceRepo extends Mock
    implements CachedServiceBookingRepository {}

ServiceCategory _service(ServiceCategoryType type, {bool isActive = true}) {
  return ServiceCategory(
    id: 'svc-${type.name}',
    nameAr: type.name,
    nameEn: type.name,
    type: type,
    isActive: isActive,
    createdAt: DateTime(2024),
  );
}

Future<AppLocalizations> _pumpHome(
  WidgetTester tester, {
  required List<ServiceCategory> services,
  List<PlatformCategory> categories = const <PlatformCategory>[],
}) async {
  tester.view.physicalSize = const Size(430, 941);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final serviceRepo = _MockCachedServiceRepo();
  when(() => serviceRepo.getCategories()).thenAnswer((_) async => services);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authStateProvider.overrideWith(_FakeAuthNotifier.new),
        userLocationProvider.overrideWith(_FakeLocationNotifier.new),
        nearbyMerchantsProvider.overrideWith((_) async => <Merchant>[]),
        activeCategoriesProvider.overrideWith((_) async => categories),
        discoveryEntriesProvider
            .overrideWith((_) async => <DiscoveryEntry>[]),
        activeCampaignsProvider.overrideWith((_) async => <Campaign>[]),
        unreadCountProvider.overrideWith((_) async => 0),
        cachedServiceBookingRepositoryProvider.overrideWithValue(serviceRepo),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: HomePage(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
  return AppLocalizations.of(tester.element(find.byType(HomePage)));
}

void main() {
  testWidgets(
    'a service category missing from the loaded table (disabled in '
    'admin) does not reappear through the fixed priority defaults',
    (tester) async {
      final l10n = await _pumpHome(
        tester,
        services: [_service(ServiceCategoryType.plumbing)],
      );

      expect(find.text(l10n.serviceCategoryPlumbing), findsOneWidget);
      expect(find.text(l10n.serviceCategoryDoctor), findsNothing);
      expect(find.text(l10n.serviceCategoryTeacher), findsNothing);
    },
  );

  testWidgets(
    'an explicitly inactive service category is hidden from home',
    (tester) async {
      final l10n = await _pumpHome(
        tester,
        services: [
          _service(ServiceCategoryType.plumbing, isActive: false),
          _service(ServiceCategoryType.electrical),
        ],
      );

      expect(find.text(l10n.serviceCategoryElectrical), findsOneWidget);
      expect(find.text(l10n.serviceCategoryPlumbing), findsNothing);
    },
  );

  testWidgets(
    'a platform category tile representing a disabled service '
    'category is hidden once services have loaded',
    (tester) async {
      final l10n = await _pumpHome(
        tester,
        services: [_service(ServiceCategoryType.electrical)],
        categories: const [
          PlatformCategory(
            id: 'c-plumbing',
            name: 'Plumbing',
            nameAr: 'سباكة',
            nameEn: 'Plumbing',
          ),
        ],
      );

      expect(find.text(l10n.serviceCategoryElectrical), findsOneWidget);
      expect(find.text('Plumbing'), findsNothing);
      expect(find.text(l10n.serviceCategoryPlumbing), findsNothing);
    },
  );

  testWidgets(
    'all service categories disabled shows an honest empty strip, '
    'not the fixed defaults',
    (tester) async {
      final l10n = await _pumpHome(
        tester,
        services: const <ServiceCategory>[],
      );

      expect(
        find.byKey(const ValueKey('home_categories_empty')),
        findsOneWidget,
      );
      expect(find.text(l10n.serviceCategoryDoctor), findsNothing);
      expect(find.text(l10n.serviceCategoryPlumbing), findsNothing);
    },
  );
}
