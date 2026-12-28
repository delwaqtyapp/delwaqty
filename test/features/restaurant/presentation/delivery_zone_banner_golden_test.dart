import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/delivery_zone_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

class _EmptyZoneRepository implements DeliveryZoneRepository {
  @override
  Future<List<DeliveryZone>> getZones(String merchantId) async => const [];

  @override
  Future<DeliveryZone?> getZoneById(String id) async => null;

  @override
  Future<DeliveryZone> createZone(DeliveryZone zone) async => zone;

  @override
  Future<DeliveryZone> updateZone(DeliveryZone zone) async => zone;

  @override
  Future<void> deleteZone(String id) async {}
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
  });

  Widget app({required Locale locale, required ThemeData theme}) =>
      RepaintBoundary(
        key: const ValueKey('capture'),
        child: ProviderScope(
          overrides: [
            deliveryZoneRepositoryProvider.overrideWithValue(
              _EmptyZoneRepository(),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: theme,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  // The banner as the restaurant page renders it: the
                  // card alone inside the glass shell, no section
                  // header over it.
                  child: GlassCard(child: DeliveryZoneCard(merchantId: 'm1')),
                ),
              ),
            ),
          ),
        ),
      );

  Future<void> capture(
    WidgetTester tester, {
    required Locale locale,
    required ThemeData theme,
    required String golden,
  }) async {
    setGoldenViewport(tester);
    await tester.pumpWidget(app(locale: locale, theme: theme));
    await tester.pumpAndSettle();
    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('capture')),
      golden,
    );
  }

  testWidgets('empty-zones banner, Arabic, light', (tester) async {
    await capture(
      tester,
      locale: const Locale('ar'),
      theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
      golden: 'goldens/delivery_zone_banner_ar_light.png',
    );
  });

  testWidgets('empty-zones banner, Arabic, dark', (tester) async {
    await capture(
      tester,
      locale: const Locale('ar'),
      theme: AppTheme.darkTheme(fontFamily: 'Cairo'),
      golden: 'goldens/delivery_zone_banner_ar_dark.png',
    );
  });

  testWidgets('empty-zones banner, English, light', (tester) async {
    await capture(
      tester,
      locale: const Locale('en'),
      theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
      golden: 'goldens/delivery_zone_banner_en_light.png',
    );
  });

  testWidgets('empty-zones banner, English, dark', (tester) async {
    await capture(
      tester,
      locale: const Locale('en'),
      theme: AppTheme.darkTheme(fontFamily: 'Cairo'),
      golden: 'goldens/delivery_zone_banner_en_dark.png',
    );
  });
}
