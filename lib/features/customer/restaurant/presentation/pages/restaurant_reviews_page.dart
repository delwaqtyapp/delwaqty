import 'dart:async';

import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/review.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/app_snackbar.dart';
import 'package:delwaqty/shared/widgets/skeleton_loader.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_review_section.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/reviewer_avatar.dart';

class ReviewsState {
  const ReviewsState({
    this.reviews = const [],
    this.hasMore = true,
    this.isLoadingMore = false,
    this.offset = 0,
  });
  final List<Review> reviews;
  final bool hasMore;
  final bool isLoadingMore;
  final int offset;

  ReviewsState copyWith({
    List<Review>? reviews,
    bool? hasMore,
    bool? isLoadingMore,
    int? offset,
  }) {
    return ReviewsState(
      reviews: reviews ?? this.reviews,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      offset: offset ?? this.offset,
    );
  }
}

class RestaurantReviewsNotifier extends AsyncNotifier<ReviewsState> {
  RestaurantReviewsNotifier(this.merchantId);

  final String merchantId;
  static const _limit = 10;

  @override
  FutureOr<ReviewsState> build() async {
    final repo = ref.watch(reviewRepositoryProvider);
    final reviews = await repo.getMerchantReviews(
      merchantId,
      limit: _limit,
      offset: 0,
    );
    return ReviewsState(
      reviews: reviews,
      hasMore: reviews.length >= _limit,
      offset: reviews.length,
    );
  }

  Future<void> loadNextPage() async {
    final currentState = state.value;
    if (currentState == null ||
        currentState.isLoadingMore ||
        !currentState.hasMore)
      return;

    state = AsyncValue.data(currentState.copyWith(isLoadingMore: true));

    try {
      final repo = ref.read(reviewRepositoryProvider);
      final reviews = await repo.getMerchantReviews(
        merchantId,
        limit: _limit,
        offset: currentState.offset,
      );

      final newReviews = [...currentState.reviews, ...reviews];
      state = AsyncValue.data(
        currentState.copyWith(
          reviews: newReviews,
          hasMore: reviews.length >= _limit,
          isLoadingMore: false,
          offset: currentState.offset + reviews.length,
        ),
      );
    } catch (_) {
      state = AsyncValue.data(currentState.copyWith(isLoadingMore: false));
    }
  }
}

final restaurantReviewsProvider = AsyncNotifierProvider.autoDispose
    .family<RestaurantReviewsNotifier, ReviewsState, String>(
      (merchantId) => RestaurantReviewsNotifier(merchantId),
    );

/// Why the write-review button may refuse to open. The server enforces the
/// same rules in the reviews INSERT policy (migration 545); this only lets
/// the page explain the rule before the user types a review.
enum MerchantReviewEligibility { allowed, noDeliveredOrder, alreadyReviewed }

final merchantReviewEligibilityProvider = FutureProvider.autoDispose
    .family<MerchantReviewEligibility, String>((ref, merchantId) async {
      final repo = ref.watch(reviewRepositoryProvider);
      if (await repo.hasOrderlessMerchantReview(merchantId)) {
        return MerchantReviewEligibility.alreadyReviewed;
      }
      if (await repo.hasDeliveredOrderForMerchant(merchantId)) {
        return MerchantReviewEligibility.allowed;
      }
      return MerchantReviewEligibility.noDeliveredOrder;
    });

final _summaryProvider = FutureProvider.family<ReviewSummary, String>((
  ref,
  merchantId,
) async {
  final repo = ref.watch(reviewRepositoryProvider);
  return repo.getMerchantRatingSummary(merchantId);
});

final _merchantAggregateProvider = FutureProvider.family<Merchant?, String>((
  ref,
  merchantId,
) async {
  final repo = ref.watch(merchantRepositoryProvider);
  return repo.getMerchantById(merchantId);
});

class RestaurantReviewsPage extends ConsumerStatefulWidget {
  const RestaurantReviewsPage({super.key, required this.merchantId});

  final String merchantId;

  @override
  ConsumerState<RestaurantReviewsPage> createState() =>
      _RestaurantReviewsPageState();
}

class _RestaurantReviewsPageState extends ConsumerState<RestaurantReviewsPage> {
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref
          .read(restaurantReviewsProvider(widget.merchantId).notifier)
          .loadNextPage();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final reviewsAsync = ref.watch(
      restaurantReviewsProvider(widget.merchantId),
    );
    final summaryAsync = ref.watch(_summaryProvider(widget.merchantId));
    final merchantAsync = ref.watch(
      _merchantAggregateProvider(widget.merchantId),
    );
    // Watched so the first tap on the write button already has the answer.
    ref.watch(merchantReviewEligibilityProvider(widget.merchantId));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.reviews)),
      body: Column(
        children: [
          merchantAsync.when(
            data: (merchant) => merchant == null
                ? const SizedBox.shrink()
                : _RatingSummary(
                    merchant: merchant,
                    reviewSummary: summaryAsync.asData?.value,
                  ),
            loading: () => const SkeletonListTile(),
            error: (_, _) => const SizedBox.shrink(),
          ),
          const Divider(),
          Expanded(
            child: reviewsAsync.when(
              data: (reviewsState) {
                final reviews = reviewsState.reviews;
                if (reviews.isEmpty) {
                  return Center(
                    child: PremiumEmptyState(
                      art: GenieKind.merchantReviews,
                      icon: Icons.reviews_outlined,
                      title: l10n.noReviewsYet,
                      message: l10n.beTheFirst,
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(
                      restaurantReviewsProvider(widget.merchantId),
                    );
                    ref.invalidate(_summaryProvider(widget.merchantId));
                    ref.invalidate(
                      _merchantAggregateProvider(widget.merchantId),
                    );
                  },
                  child: ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: reviews.length + (reviewsState.hasMore ? 1 : 0),
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      if (index == reviews.length) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final review = reviews[index];
                      return AnimatedFadeIn(
                        delay: Duration(milliseconds: index * 60),
                        child: _ReviewTile(review: review),
                      );
                    },
                  ),
                );
              },
              loading: () => const RestaurantReviewsSkeleton(),
              // Same rule as the offers page: a failed read is a retry, not a
              // dead end. The summary strip above keeps its blank - the list
              // below it carries the action, and a retry that reloads the list
              // reloads the summary with it.
              error: (_, _) => Center(
                child: ErrorState(
                  art: GenieKind.error,
                  message: l10n.errorLoading,
                  onRetry: () {
                    ref.invalidate(
                      restaurantReviewsProvider(widget.merchantId),
                    );
                    ref.invalidate(_summaryProvider(widget.merchantId));
                    ref.invalidate(
                      _merchantAggregateProvider(widget.merchantId),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _onWriteReviewPressed(context),
        icon: const Icon(Icons.edit_outlined),
        label: Text(l10n.writeReview),
      ),
    );
  }

  Future<void> _onWriteReviewPressed(BuildContext context) async {
    // Await the probes so even a first tap before the watch resolved gets the
    // real answer; on a lookup failure the server still enforces the rule.
    MerchantReviewEligibility? eligibility;
    try {
      eligibility = await ref.read(
        merchantReviewEligibilityProvider(widget.merchantId).future,
      );
    } catch (_) {
      eligibility = null;
    }
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);
    switch (eligibility) {
      case MerchantReviewEligibility.noDeliveredOrder:
        _showEligibilityDialog(context, l10n.reviewNeedsDeliveredOrder);
      case MerchantReviewEligibility.alreadyReviewed:
        _showEligibilityDialog(context, l10n.reviewAlreadyRatedStore);
      case MerchantReviewEligibility.allowed || null:
        _showWriteReviewSheet(context);
    }
  }

  void _showEligibilityDialog(BuildContext context, String message) {
    showDialog<void>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (context) => GlassDialog(
        genieAsset: GenieKind.merchantReviews.path,
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLocalizations.of(context).ok),
          ),
        ],
      ),
    );
  }

  void _showWriteReviewSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _WriteReviewSheet(merchantId: widget.merchantId),
    );
  }
}

class _RatingSummary extends StatelessWidget {
  const _RatingSummary({required this.merchant, this.reviewSummary});

  final Merchant merchant;
  final ReviewSummary? reviewSummary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final averagePanel = Column(
            children: [
              Text(
                merchant.rating.toStringAsFixed(1),
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(5, (i) {
                  final filled = i < merchant.rating.round();
                  return Icon(
                    filled ? Icons.star_rounded : Icons.star_border_rounded,
                    size: 18,
                    color: AppColors.rating,
                  );
                }),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.basedOnReviews(merchant.ratingCount.toString()),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          );
          final summary = reviewSummary;
          if (summary == null) return averagePanel;

          // This aggregate includes product-specific rows. Label its population
          // instead of presenting its histogram as the merchant-only aggregate.
          final reviewBreakdown = Column(
            children: [
              Text(
                l10n.ratingBreakdownIncludesProducts(
                  summary.totalReviews.toString(),
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              _RatingBar(
                label: '5',
                count: summary.fiveStarCount,
                total: summary.totalReviews,
              ),
              _RatingBar(
                label: '4',
                count: summary.fourStarCount,
                total: summary.totalReviews,
              ),
              _RatingBar(
                label: '3',
                count: summary.threeStarCount,
                total: summary.totalReviews,
              ),
              _RatingBar(
                label: '2',
                count: summary.twoStarCount,
                total: summary.totalReviews,
              ),
              _RatingBar(
                label: '1',
                count: summary.oneStarCount,
                total: summary.totalReviews,
              ),
            ],
          );
          // On narrow widths (small phones, large text scale) the side by
          // side layout starves the histogram, so stack the panels.
          if (constraints.maxWidth < 300) {
            return Column(
              children: [
                averagePanel,
                const SizedBox(height: 16),
                reviewBreakdown,
              ],
            );
          }
          return Row(
            children: [
              averagePanel,
              const SizedBox(width: 24),
              Expanded(child: reviewBreakdown),
            ],
          );
        },
      ),
    );
  }
}

class _RatingBar extends StatelessWidget {
  const _RatingBar({
    required this.label,
    required this.count,
    required this.total,
  });

  final String label;
  final int count;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = total > 0 ? count / total : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            child: Text(label, style: theme.textTheme.labelSmall),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(
                  count > 0
                      ? AppColors.rating
                      : theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                count.toString(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.end,
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.review});

  final Review review;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ReviewerAvatar(
                name: review.userName,
                photoUrl: review.reviewerAvatarUrl,
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      review.userName ?? l10n.user,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Row(
                      children: List.generate(5, (i) {
                        return Icon(
                          i < review.rating.round()
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          size: 14,
                          color: AppColors.rating,
                        );
                      }),
                    ),
                  ],
                ),
              ),
              if (review.createdAt != null)
                Flexible(
                  child: Text(
                    _formatDate(review.createdAt!, l10n),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
          if (review.comment != null && review.comment!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(review.comment!, style: theme.textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }

  String _formatDate(DateTime date, AppLocalizations l10n) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inDays > 30) return '${date.day}/${date.month}/${date.year}';
    if (diff.inDays > 0) return l10n.daysAgo(diff.inDays);
    if (diff.inHours > 0) return l10n.hoursAgo(diff.inHours);
    if (diff.inMinutes > 0) return l10n.minutesAgo(diff.inMinutes);
    return l10n.justNow;
  }
}

class _WriteReviewSheet extends ConsumerStatefulWidget {
  const _WriteReviewSheet({required this.merchantId});

  final String merchantId;

  @override
  ConsumerState<_WriteReviewSheet> createState() => _WriteReviewSheetState();
}

class _WriteReviewSheetState extends ConsumerState<_WriteReviewSheet> {
  double _rating = 5;
  final _commentController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.3,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.writeReview,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.yourRating,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: List.generate(5, (i) {
                return GestureDetector(
                  onTap: () => setState(() => _rating = (i + 1).toDouble()),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Icon(
                      i < _rating.round()
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: 36,
                      color: AppColors.rating,
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _commentController,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: l10n.yourReview,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _isSubmitting ? null : _submitReview,
                child: _isSubmitting
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.colorScheme.onPrimary,
                        ),
                      )
                    : Text(l10n.submitReview),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitReview() async {
    final auth = ref.read(authStateProvider);
    if (auth is! AuthAuthenticated) {
      if (mounted) {
        AppSnackbar.error(context, message: AppLocalizations.of(context).login);
      }
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      final repo = ref.read(reviewRepositoryProvider);
      await repo.submitReview(
        merchantId: widget.merchantId,
        userId: auth.user.id,
        rating: _rating,
        comment: _commentController.text.isNotEmpty
            ? _commentController.text
            : null,
      );
      if (mounted) {
        ref.invalidate(restaurantReviewsProvider(widget.merchantId));
        ref.invalidate(_summaryProvider(widget.merchantId));
        ref.invalidate(_merchantAggregateProvider(widget.merchantId));
        ref.invalidate(merchantReviewEligibilityProvider(widget.merchantId));
        AppSnackbar.success(
          context,
          message: AppLocalizations.of(context).reviewSubmitted,
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        // Show the eligibility message only when the probe agrees, so an
        // unrelated 42501 (some other permission refusal) stays generic.
        final eligibility = ref
            .read(merchantReviewEligibilityProvider(widget.merchantId))
            .value;
        final message =
            isReviewNotEligibleError(e) &&
                eligibility == MerchantReviewEligibility.noDeliveredOrder
            ? l10n.reviewNeedsDeliveredOrder
            : isDuplicateReviewError(e)
            ? l10n.reviewAlreadyRatedStore
            : l10n.error;
        AppSnackbar.error(context, message: message);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }
}
