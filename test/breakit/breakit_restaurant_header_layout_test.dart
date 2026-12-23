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
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';

final _longMerchantName = List.filled(12, '\u0645\u0637\u0639\u0645').join(' ');

final _merchant = Merchant(
  id: 'restaurant-header-layout',
  name: _longMerchantName,
  type: MerchantType.restaurant,
  latitude: 30.04,
  longitude: 31.24,
  address: 'Maadi',
  rating: 4.3,
  ratingCount: 128,
  isOpenNow: true,
  isVerified: true,
  createdAt: DateTime.utc(2026, 1, 1),
);

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  for (final scenario in [
    (
      width: 320.0,
      locale: const Locale('ar'),
      scale: 2.0,
      golden: 'goldens/restaurant_header_320_2x_ar.png',
    ),
    (
      width: 360.0,
      locale: const Locale('ar'),
      scale: 2.0,
      golden: 'goldens/restaurant_header_360_2x_ar.png',
    ),
    (width: 320.0, locale: const Locale('en'), scale: 2.0, golden: null),
  ]) {
    testWidgets(
      'bounds the restaurant title at ${scenario.width}dp, ${scenario.locale.languageCode}, ${scenario.scale}x',
      (tester) async {
        await _pumpPage(
          tester,
          width: scenario.width,
          locale: scenario.locale,
          textScale: scenario.scale,
        );

        final titleFinder = find.text(_longMerchantName);
        expect(titleFinder, findsOneWidget);
        final title = tester.widget<Text>(titleFinder);

        final titleParagraph = tester.renderObject<RenderParagraph>(
          titleFinder,
        );
        final titleRect =
            titleParagraph.localToGlobal(Offset.zero) & titleParagraph.size;
        expect(titleRect.top, greaterThanOrEqualTo(0));
        expect(titleRect.left, greaterThanOrEqualTo(0));
        expect(titleRect.right, lessThanOrEqualTo(scenario.width));
        expect(titleRect.bottom, lessThanOrEqualTo(240));
        expect(title.maxLines, 2);
        expect(title.overflow, TextOverflow.ellipsis);

        final context = tester.element(find.byType(RestaurantDetailPage));
        final l10n = AppLocalizations.of(context);
        for (final tooltip in [
          l10n.back,
          l10n.reviews,
          l10n.share,
          l10n.viewCart,
        ]) {
          final action = find.byTooltip(tooltip);
          expect(action, findsOneWidget);
          expect(
            tester.getRect(action).overlaps(titleRect),
            isFalse,
            reason: 'the title must not cover the "$tooltip" header action',
          );
        }

        if (scenario.golden case final golden?) {
          await expectLater(
            find.byKey(const ValueKey('restaurant-page-capture')),
            matchesGoldenFile(golden),
          );
        }

        if (scenario.width == 320 && scenario.locale.languageCode == 'ar') {
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -500),
          );
          await tester.pumpAndSettle();
          final collapsedRect =
              tester
                  .renderObject<RenderParagraph>(titleFinder)
                  .localToGlobal(Offset.zero) &
              tester.renderObject<RenderParagraph>(titleFinder).size;
          expect(collapsedRect.top, greaterThanOrEqualTo(0));
          for (final tooltip in [
            l10n.back,
            l10n.reviews,
            l10n.share,
            l10n.viewCart,
          ]) {
            expect(
              tester.getRect(find.byTooltip(tooltip)).overlaps(collapsedRect),
              isFalse,
            );
          }
        }
      },
    );
  }
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required double width,
  required Locale locale,
  required double textScale,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final theme = AppTheme.lightTheme(fontFamily: 'Cairo');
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
        deliveryZonesProvider.overrideWith((ref, id) async => const []),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: theme,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: const RepaintBoundary(
              key: ValueKey('restaurant-page-capture'),
              child: RestaurantDetailPage(
                merchantId: 'restaurant-header-layout',
              ),
            ),
          ),
        ),
      ),
    ),
  );

  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 150));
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
  Future<List<Branch>> getBranches(String merchantId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyHoursRepository implements WorkingHoursRepository {
  @override
  Future<List<WorkingHours>> getHours(
    String merchantId, {
    String? branchId,
  }) async => const [];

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
  Future<List<Offer>> getActiveOffers(String merchantId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
