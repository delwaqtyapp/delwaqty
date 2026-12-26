import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/review.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/review_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_reviews_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

const _merchantId = 'merchant-1';

class _MerchantRepository implements MerchantRepository {
  _MerchantRepository(this.merchant);

  final Merchant merchant;

  @override
  Future<Merchant?> getMerchantById(String id) async => merchant;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _ReviewRepository implements ReviewRepository {
  _ReviewRepository(this.review, this.summary);

  final Review review;
  final ReviewSummary summary;

  @override
  Future<List<Review>> getMerchantReviews(
    String merchantId, {
    int? limit,
    int? offset,
  }) async => [review];

  @override
  Future<ReviewSummary> getMerchantRatingSummary(String merchantId) async =>
      summary;

  @override
  Future<bool> hasOrderlessMerchantReview(String merchantId) async => false;

  @override
  Future<bool> hasDeliveredOrderForMerchant(String merchantId) async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  testWidgets(
    'headline uses merchant aggregate and labels the broader review breakdown',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final merchant = Merchant(
        id: _merchantId,
        name: 'مطعم تجريبي',
        type: MerchantType.restaurant,
        latitude: 30.0,
        longitude: 31.0,
        rating: 4.4,
        ratingCount: 312,
        createdAt: DateTime(2026, 1, 1),
      );
      final review = Review(
        id: 'review-1',
        merchantId: _merchantId,
        userId: 'user-1',
        userName: 'عميل',
        productId: 'product-1',
        rating: 4,
        comment: 'تقييم منتج واحد',
        createdAt: DateTime(2026, 12, 1),
      );
      final reviewSummary = ReviewSummary(
        averageRating: 4.0,
        totalReviews: 1,
        fourStarCount: 1,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            merchantRepositoryProvider.overrideWithValue(
              _MerchantRepository(merchant),
            ),
            reviewRepositoryProvider.overrideWithValue(
              _ReviewRepository(review, reviewSummary),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('ar'),
            theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const RestaurantReviewsPage(merchantId: _merchantId),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      final l10n = AppLocalizations.of(
        tester.element(find.byType(RestaurantReviewsPage)),
      );
      expect(find.text('4.4'), findsOneWidget);
      expect(find.text(l10n.basedOnReviews('312')), findsOneWidget);
      expect(
        find.text(l10n.ratingBreakdownIncludesProducts('1')),
        findsOneWidget,
      );
      expect(find.text('تقييم منتج واحد'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
