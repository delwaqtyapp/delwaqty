import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';

/// A review can be submitted once a star rating (1-5) is chosen and no
/// submission is in flight.
bool canSubmitReview({required int rating, required bool submitting}) =>
    !submitting && rating >= 1 && rating <= 5;

/// True when [e] is the database refusing a second review for the same order
/// (unique violation, SQLSTATE 23505). Repositories wrap the PostgREST error
/// as text, so the carried code is matched as well as the raw exception.
bool isDuplicateReviewError(Object e) {
  if (e is PostgrestException && e.code == '23505') return true;
  // Wrapped in a repository exception: the unique-index names in the review
  // flows all mention "review" (reviews_one_per_order, uq_service_reviews_*),
  // so an unrelated 23505 elsewhere is not misread as a duplicate review.
  final text = e.toString();
  return text.contains('code: 23505') && text.contains('review');
}

/// Whether this order already has a review, so the card stays hidden on every
/// later visit. A failed lookup counts as "no review": the server still
/// refuses a duplicate.
final orderReviewedProvider = FutureProvider.autoDispose.family<bool, String>((
  ref,
  orderId,
) async {
  try {
    final rows = await ref
        .watch(supabaseClientProvider)
        .from('reviews')
        .select('id')
        .eq('order_id', orderId)
        .limit(1);
    return rows.isNotEmpty;
  } catch (_) {
    return false;
  }
});

/// Post-delivery merchant review card on the order tracking page: stars plus
/// an optional written comment, submitted against the order's merchant.
/// (DriverRatingSection rates the delivery; this rates the food/store.)
class MerchantReviewSection extends ConsumerStatefulWidget {
  const MerchantReviewSection({
    super.key,
    required this.orderId,
    required this.merchantId,
  });

  final String orderId;
  final String merchantId;

  @override
  ConsumerState<MerchantReviewSection> createState() =>
      _MerchantReviewSectionState();
}

class _MerchantReviewSectionState extends ConsumerState<MerchantReviewSection> {
  int _rating = 0;
  bool _submitting = false;
  bool _submitted = false;
  final _commentController = TextEditingController();

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!canSubmitReview(rating: _rating, submitting: _submitting)) return;
    final auth = ref.read(authStateProvider);
    final userId = auth is AuthAuthenticated ? auth.user.id : null;
    if (userId == null) return;
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(reviewRepositoryProvider)
          .submitReview(
            merchantId: widget.merchantId,
            userId: userId,
            orderId: widget.orderId,
            rating: _rating.toDouble(),
            comment: _commentController.text.trim().isEmpty
                ? null
                : _commentController.text.trim(),
          );
      if (mounted) setState(() => _submitted = true);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.reviewSubmitted)),
      );
    } catch (e) {
      if (isDuplicateReviewError(e)) {
        if (mounted) setState(() => _submitted = true);
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(l10n.reviewAlreadySubmitted)),
        );
      } else {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    final alreadyReviewed = ref
        .watch(orderReviewedProvider(widget.orderId))
        .maybeWhen(data: (v) => v, orElse: () => false);
    final stillLoading = ref
        .watch(orderReviewedProvider(widget.orderId))
        .isLoading;
    if (stillLoading && !_submitted) return const SizedBox.shrink();

    if (_submitted || alreadyReviewed) {
      return AnimatedFadeIn(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    alreadyReviewed
                        ? l10n.reviewAlreadySubmitted
                        : l10n.reviewSubmitted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 200),
      child: Card(
        key: const ValueKey('merchantReviewCard'),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.rateOrder,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (i) {
                  final star = i + 1;
                  return IconButton(
                    tooltip: l10n.yourRating,
                    icon: Icon(
                      star <= _rating
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: star <= _rating ? AppColors.rating : null,
                      size: 36,
                    ),
                    onPressed: () => setState(() => _rating = star),
                  );
                }),
              ),
              TextField(
                controller: _commentController,
                maxLines: 3,
                maxLength: 500,
                decoration: InputDecoration(
                  hintText: l10n.writeReview,
                  labelText: l10n.yourReview,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed:
                    canSubmitReview(rating: _rating, submitting: _submitting)
                    ? _submit
                    : null,
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.submitReview),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
