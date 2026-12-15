import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/delivery_zone_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeZoneRepository implements DeliveryZoneRepository {
  _FakeZoneRepository(this.zones);

  final List<DeliveryZone> zones;

  @override
  Future<List<DeliveryZone>> getZones(String merchantId) async => zones;

  @override
  Future<DeliveryZone?> getZoneById(String id) async => null;

  @override
  Future<DeliveryZone> createZone(DeliveryZone zone) async => zone;

  @override
  Future<DeliveryZone> updateZone(DeliveryZone zone) async => zone;

  @override
  Future<void> deleteZone(String id) async {}
}

class _ThrowingZoneRepository implements DeliveryZoneRepository {
  @override
  Future<List<DeliveryZone>> getZones(String merchantId) async =>
      throw StateError('zones fetch failed');

  @override
  Future<DeliveryZone?> getZoneById(String id) async => null;

  @override
  Future<DeliveryZone> createZone(DeliveryZone zone) async => zone;

  @override
  Future<DeliveryZone> updateZone(DeliveryZone zone) async => zone;

  @override
  Future<void> deleteZone(String id) async {}
}

const _bannerEn =
    'Delivery is available for this store — the delivery fee and time '
    'are shown at checkout';
const _bannerAr =
    'التوصيل متاح لهذا المحل — رسوم التوصيل ووقته يظهران عند إتمام الطلب';

DeliveryZone _zone(String name, {required bool isActive}) => DeliveryZone(
  id: 'z-$name',
  merchantId: 'm1',
  name: name,
  radiusKm: 5,
  deliveryFee: 15,
  isActive: isActive,
  createdAt: DateTime(2026),
);

Widget _wrap(
  List<DeliveryZone> zones, {
  Locale locale = const Locale('en'),
  DeliveryZoneRepository? repository,
}) {
  return ProviderScope(
    overrides: [
      deliveryZoneRepositoryProvider.overrideWithValue(
        repository ?? _FakeZoneRepository(zones),
      ),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: const Scaffold(body: DeliveryZoneCard(merchantId: 'm1')),
    ),
  );
}

void main() {
  group('DeliveryZoneCard', () {
    testWidgets('a closed zone never renders as available delivery', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap([
          _zone('Open Zone', isActive: true),
          _zone('Closed Zone', isActive: false),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Open Zone'), findsOneWidget);
      expect(find.text('Closed Zone'), findsNothing);
    });

    testWidgets('only closed zones: no zone rows, the banner shows, '
        'and no false "delivery not available" claim', (tester) async {
      await tester.pumpWidget(_wrap([_zone('Closed Zone', isActive: false)]));
      await tester.pumpAndSettle();

      expect(find.text('Closed Zone'), findsNothing);
      // The server still delivers under its fallback reach (672), so the
      // card must not claim delivery is unavailable; it states that
      // delivery is available and the fee and time appear at checkout.
      expect(find.text(_bannerEn), findsOneWidget);
      expect(find.text('Delivery not available'), findsNothing);
    });

    testWidgets('no zones at all: the banner shows and no false '
        'unavailable claim', (tester) async {
      await tester.pumpWidget(_wrap(const []));
      await tester.pumpAndSettle();

      expect(find.text(_bannerEn), findsOneWidget);
      expect(find.byIcon(Icons.local_shipping_outlined), findsOneWidget);
      expect(find.text('Delivery not available'), findsNothing);
    });

    testWidgets('a failed zones fetch stays silent: no banner', (tester) async {
      await tester.pumpWidget(
        _wrap(const [], repository: _ThrowingZoneRepository()),
      );
      await tester.pumpAndSettle();

      // The banner claims availability, so it may only follow a
      // successful fetch; an error must not produce it.
      expect(find.text(_bannerEn), findsNothing);
      expect(find.byIcon(Icons.local_shipping_outlined), findsNothing);
      expect(find.text('Delivery not available'), findsNothing);
    });

    testWidgets('no zones at all (ar): the banner shows and no false '
        'unavailable claim', (tester) async {
      await tester.pumpWidget(_wrap(const [], locale: const Locale('ar')));
      await tester.pumpAndSettle();

      expect(find.text(_bannerAr), findsOneWidget);
      expect(find.text('التوصيل غير متاح'), findsNothing);
      expect(find.text('Delivery not available'), findsNothing);
    });

    testWidgets('active zones render with fee and radius', (tester) async {
      await tester.pumpWidget(_wrap([_zone('Open Zone', isActive: true)]));
      await tester.pumpAndSettle();

      expect(find.text('Open Zone'), findsOneWidget);
      expect(find.textContaining('5.0'), findsOneWidget);
      expect(find.text(_bannerEn), findsNothing);
    });
  });
}
