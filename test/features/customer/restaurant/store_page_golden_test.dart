// The store page as the customer first sees it, at the size the founder's
// frame was taken (390), in both themes.
//
// Three of the four defects reported on 19 Dec are visible only here: the
// ground the shop name sits on, whether the rating carries its number, and
// whether the cart control is inside the frame. The scrim is drawn over the
// hero, so the golden is what proves it is there - a widget assertion would
// pass on a gradient with the wrong stops.
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/branch.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/restaurant_settings.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/working_hours.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/branch_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/offer_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/restaurant_settings_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/working_hours_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_detail_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

final _merchant = Merchant(
  id: 'merchant-1',
  name: 'مطعم البرنس',
  type: MerchantType.restaurant,
  latitude: 30.04,
  longitude: 31.24,
  address: 'شارع الجمهورية، حلوان',
  rating: 4.3,
  ratingCount: 128,
  description: 'مشويات وكشري وطواجن على الأصول',
  isOpenNow: true,
  isVerified: true,
  estimatedDeliveryMinutes: 35,
  deliveryFee: 15,
  minimumOrder: 50,
  createdAt: DateTime.utc(2026, 1, 1),
);

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  Future<void> pumpStorePage(WidgetTester tester, {required bool dark}) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          merchantRepositoryProvider.overrideWithValue(
            _FixedMerchantRepository(),
          ),
          branchRepositoryProvider.overrideWithValue(_EmptyBranchRepository()),
          workingHoursRepositoryProvider.overrideWithValue(
            _EmptyHoursRepository(),
          ),
          restaurantSettingsRepositoryProvider.overrideWithValue(
            _NoSettingsRepository(),
          ),
          offerRepositoryProvider.overrideWithValue(_NoOffersRepository()),
          deliveryZonesProvider.overrideWith(
            (ref, id) async => const <DeliveryZone>[],
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          darkTheme: AppTheme.darkTheme(fontFamily: 'Cairo'),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: const RepaintBoundary(
            key: ValueKey('capture'),
            child: RestaurantDetailPage(merchantId: 'merchant-1'),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  for (final dark in [false, true]) {
    final name = dark ? 'dark' : 'light';
    testWidgets('store page 390 $name', (tester) async {
      await pumpStorePage(tester, dark: dark);
      // Positive control: the page is the store page, not an error or an
      // empty shell, so a golden that lost its content cannot pass.
      expect(find.text('مطعم البرنس'), findsOneWidget);
      // No glyph may be a box: the hero's name is the text this page exists
      // to get right, and a frame of missing fonts would pin it wrong.
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'NotoSansCyrillic', 'MaterialIcons'},
      );
      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/store_page_390_$name.png',
      );
    });
  }
}

class _FixedMerchantRepository implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => _merchant;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyBranchRepository implements BranchRepository {
  @override
  Future<List<Branch>> getBranches(String merchantId) async => const <Branch>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyHoursRepository implements WorkingHoursRepository {
  @override
  Future<List<WorkingHours>> getHours(
    String merchantId, {
    String? branchId,
  }) async => const <WorkingHours>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _NoSettingsRepository implements RestaurantSettingsRepository {
  @override
  Future<RestaurantSettings?> getSettings(String merchantId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _NoOffersRepository implements OfferRepository {
  @override
  Future<List<Offer>> getActiveOffers(String merchantId) async =>
      const <Offer>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
