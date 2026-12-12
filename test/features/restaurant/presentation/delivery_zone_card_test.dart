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

DeliveryZone _zone(String name, {required bool isActive}) => DeliveryZone(
  id: 'z-$name',
  merchantId: 'm1',
  name: name,
  radiusKm: 5,
  deliveryFee: 15,
  isActive: isActive,
  createdAt: DateTime(2026),
);

Widget _wrap(List<DeliveryZone> zones) {
  return ProviderScope(
    overrides: [
      deliveryZoneRepositoryProvider.overrideWithValue(
        _FakeZoneRepository(zones),
      ),
    ],
    child: const MaterialApp(
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: [Locale('en')],
      home: Scaffold(body: DeliveryZoneCard(merchantId: 'm1')),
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

    testWidgets('only closed zones: no zone rows and no false '
        '"delivery not available" claim', (tester) async {
      await tester.pumpWidget(_wrap([_zone('Closed Zone', isActive: false)]));
      await tester.pumpAndSettle();

      expect(find.text('Closed Zone'), findsNothing);
      // The server still delivers under its fallback reach (672), so the
      // card must not claim delivery is unavailable.
      expect(find.text('Delivery not available'), findsNothing);
    });

    testWidgets('no zones at all: no false unavailable claim', (tester) async {
      await tester.pumpWidget(_wrap(const []));
      await tester.pumpAndSettle();

      expect(find.text('Delivery not available'), findsNothing);
    });

    testWidgets('active zones render with fee and radius', (tester) async {
      await tester.pumpWidget(_wrap([_zone('Open Zone', isActive: true)]));
      await tester.pumpAndSettle();

      expect(find.text('Open Zone'), findsOneWidget);
      expect(find.textContaining('5.0'), findsOneWidget);
    });
  });
}
