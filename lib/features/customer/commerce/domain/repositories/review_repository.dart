import 'package:delwaqty/features/customer/commerce/domain/entities/review.dart';

abstract interface class ReviewRepository {
  Future<List<Review>> getMerchantReviews(
    String merchantId, {
    int? limit,
    int? offset,
  });
  Future<List<Review>> getProductReviews(
    String productId, {
    int? limit,
    int? offset,
  });
  Future<Review?> getReviewById(String id);

  /// Whether the current user has a delivered order at this merchant. The
  /// reviews INSERT policy (migration 545) requires one; the UI asks first so
  /// it can explain the rule instead of failing on submit.
  Future<bool> hasDeliveredOrderForMerchant(String merchantId);

  /// Whether the current user already wrote a store-level (orderless) review
  /// for this merchant. The server allows only one per user and merchant.
  Future<bool> hasOrderlessMerchantReview(String merchantId);

  Future<Review> submitReview({
    required String merchantId,
    required String userId,
    String? productId,
    String? orderId,
    required double rating,
    String? comment,
    List<String>? imageUrls,
  });

  /// Merchant reply. Writes only `merchant_reply`, never the customer's
  /// `comment`.
  Future<void> replyToReview({required String reviewId, required String reply});

  Future<Review> updateReview({
    required String reviewId,
    double? rating,
    String? comment,
    List<String>? imageUrls,
  });
  Future<void> deleteReview(String reviewId);
  Future<ReviewSummary> getMerchantRatingSummary(String merchantId);
  Future<ReviewSummary> getProductRatingSummary(String productId);
  Stream<Review?> watchMerchantReviews(String merchantId);
}
