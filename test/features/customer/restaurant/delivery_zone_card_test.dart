import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/delivery_zone_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeZones implements DeliveryZoneRepository {
  _FakeZones(this.zones);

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

Widget _wrap(List<DeliveryZone> zones, Locale locale) {
  return ProviderScope(
    overrides: [
      deliveryZoneRepositoryProvider.overrideWithValue(_FakeZones(zones)),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('ar'), Locale('en')],
      home: const Scaffold(body: DeliveryZoneCard(merchantId: 'm1')),
    ),
  );
}

void main() {
  // An empty delivery_zones list does not mean delivery is unavailable:
  // create_order falls back to the merchant radius, then the platform
  // default radius (migration 672). The card must not claim otherwise.
  testWidgets('empty zones: no false "not available" label (en)', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const [], const Locale('en')));
    await tester.pumpAndSettle();

    expect(find.text('Delivery not available'), findsNothing);
    expect(
      find.text('Delivery availability and range are confirmed at checkout'),
      findsOneWidget,
    );
  });

  testWidgets('empty zones: no false "not available" label (ar)', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const [], const Locale('ar')));
    await tester.pumpAndSettle();

    expect(find.text('التوصيل غير متاح'), findsNothing);
    expect(
      find.text('يتم تأكيد إمكانية التوصيل ونطاقه عند إتمام الطلب'),
      findsOneWidget,
    );
  });

  testWidgets('declared zones still render', (tester) async {
    await tester.pumpWidget(
      _wrap([
        DeliveryZone(
          id: 'z1',
          merchantId: 'm1',
          name: 'Mit Ghamr',
          radiusKm: 5,
          createdAt: DateTime(2026),
        ),
      ], const Locale('en')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mit Ghamr'), findsOneWidget);
  });
}
