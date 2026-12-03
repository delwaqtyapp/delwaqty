// Widget tests for the review eligibility gates on the two review pages:
// tapping write with no delivered order / no completed booking / an existing
// store review explains the rule in a dialog instead of opening a form the
// server would refuse (migration 545 policies).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/review.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/review_repository.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_review_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_review.dart';
import 'package:delwaqty/features/customer/home_services/domain/repositories/service_review_repository.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_reviews_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_reviews_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _FakeReviewRepo implements ReviewRepository {
  _FakeReviewRepo({this.delivered = false, this.reviewed = false});
  final bool delivered;
  final bool reviewed;

  @override
  Future<bool> hasDeliveredOrderForMerchant(String merchantId) async =>
      delivered;
  @override
  Future<bool> hasOrderlessMerchantReview(String merchantId) async => reviewed;
  @override
  Future<List<Review>> getMerchantReviews(
    String merchantId, {
    int? limit,
    int? offset,
  }) async => const [];
  @override
  Future<ReviewSummary> getMerchantRatingSummary(String merchantId) async =>
      const ReviewSummary(averageRating: 4.5, totalReviews: 10);
  @override
  Future<List<Review>> getProductReviews(
    String productId, {
    int? limit,
    int? offset,
  }) async => const [];
  @override
  Future<Review?> getReviewById(String id) async => null;
  @override
  Future<ReviewSummary> getProductRatingSummary(String productId) async =>
      const ReviewSummary(averageRating: 0, totalReviews: 0);
  @override
  Future<Review> submitReview({
    required String merchantId,
    required String userId,
    String? productId,
    String? orderId,
    required double rating,
    String? comment,
    List<String>? imageUrls,
  }) => throw UnimplementedError();
  @override
  Future<void> replyToReview({
    required String reviewId,
    required String reply,
  }) async {}
  @override
  Future<Review> updateReview({
    required String reviewId,
    double? rating,
    String? comment,
    List<String>? imageUrls,
  }) => throw UnimplementedError();
  @override
  Future<void> deleteReview(String reviewId) async {}
  @override
  Stream<Review?> watchMerchantReviews(String merchantId) =>
      const Stream.empty();
}

class _FakeServiceReviewRepo implements ServiceReviewRepository {
  _FakeServiceReviewRepo({this.completed = false});
  final bool completed;

  @override
  Future<Map<String, ServiceReview>> getMyServiceReviews() async => const {};
  @override
  Future<bool> hasCompletedBooking(
    String categoryType, {
    String? providerId,
  }) async => completed;
  @override
  Future<List<ServiceReview>> getServiceReviews(
    String categoryType, {
    String? providerId,
  }) async => const [];
  @override
  Future<ServiceReviewSummary> getServiceRatingSummary(
    String categoryType, {
    String? providerId,
  }) async => const ServiceReviewSummary();
  @override
  Future<ServiceReview?> getMyServiceReview(
    String categoryType, {
    String? providerId,
  }) async => null;
  @override
  Future<void> submitServiceReview({
    required String userId,
    required String userName,
    required String categoryType,
    String? providerId,
    String? bookingId,
    required int rating,
    String? comment,
  }) async {}
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: AppTheme.lightTheme(),
  home: home,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
}

void main() {
  testWidgets('restaurant page: no delivered order shows the rule dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reviewRepositoryProvider.overrideWithValue(_FakeReviewRepo()),
        ],
        child: _app(const RestaurantReviewsPage(merchantId: 'm-1')),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await _settle(tester);
    expect(
      find.text(
        'You can rate this store after you receive your first order from it.',
      ),
      findsOneWidget,
    );
    expect(find.text('Submit Review'), findsNothing);
  });

  testWidgets('restaurant page: existing store review says already rated', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reviewRepositoryProvider.overrideWithValue(
            _FakeReviewRepo(delivered: true, reviewed: true),
          ),
        ],
        child: _app(const RestaurantReviewsPage(merchantId: 'm-1')),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await _settle(tester);
    expect(find.text("You've already rated this store."), findsOneWidget);
    expect(find.text('Submit Review'), findsNothing);
  });

  testWidgets('restaurant page: eligible user gets the write sheet', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reviewRepositoryProvider.overrideWithValue(
            _FakeReviewRepo(delivered: true),
          ),
        ],
        child: _app(const RestaurantReviewsPage(merchantId: 'm-1')),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await _settle(tester);
    expect(find.text('Submit Review'), findsOneWidget);
  });

  testWidgets('service page: no completed booking shows the rule dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          serviceReviewRepositoryProvider.overrideWithValue(
            _FakeServiceReviewRepo(),
          ),
        ],
        child: _app(const ServiceReviewsPage(categoryType: 'cleaning')),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    await _settle(tester);
    expect(
      find.text(
        'You can rate this service after your first booking is completed.',
      ),
      findsOneWidget,
    );
  });
}
