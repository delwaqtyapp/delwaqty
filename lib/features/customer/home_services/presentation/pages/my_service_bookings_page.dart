import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_booking.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_review.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_review_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_reviews_page.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/rating_stars.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/utils/money_format.dart';

final myServiceBookingsProvider = FutureProvider<List<ServiceBooking>>((
  ref,
) async {
  final repo = ref.watch(serviceBookingRepositoryProvider);
  return repo.getUserBookings();
});

class MyServiceBookingsPage extends ConsumerWidget {
  const MyServiceBookingsPage({super.key});

  Future<void> _cancelBooking(
    BuildContext context,
    WidgetRef ref,
    ServiceBooking booking,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (dlgCtx) => GlassDialog(
        genieAsset: GenieKind.error.path,
        title: Text(l10n.cancel),
        content: Text(l10n.cancelReservationConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: Text(l10n.no),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dlgCtx).colorScheme.error,
            ),
            child: Text(l10n.yes),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref
          .read(serviceBookingRepositoryProvider)
          .cancelBooking(booking.id);
      ref.invalidate(myServiceBookingsProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.reservationCancelled)),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  /// Opens the shared review sheet for one completed booking. The booking id
  /// goes with it: the server accepts a review only against a completed
  /// booking, and carrying it links the review to the visit it came from.
  void _rateProvider(
    BuildContext context,
    ServiceBooking booking,
    ServiceReview? myReview,
  ) {
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => WriteServiceReviewSheet(
        categoryType: booking.categoryType.name,
        providerId: booking.providerId,
        providerName: booking.providerName,
        bookingId: booking.id,
        initialRating: myReview?.rating.round(),
        initialComment: myReview?.comment,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (ref.watch(authStateProvider) is! AuthAuthenticated) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.myBookings)),
        body: Center(
          child: AppEmptyState(
            art: GenieKind.loginRequired,
            icon: Icons.event_busy_outlined,
            title: l10n.login,
            message: l10n.loginToViewServiceBookings,
            actionLabel: l10n.login,
            onAction: () => context.push('/login'),
          ),
        ),
      );
    }

    final bookingsAsync = ref.watch(myServiceBookingsProvider);
    // One query for every review this user wrote, so each completed booking
    // shows the rating it already has instead of a fresh one per card.
    final myReviewsAsync = ref.watch(myServiceReviewsProvider);
    final myReviews =
        myReviewsAsync.asData?.value ?? const <String, ServiceReview>{};
    // Until the map is in hand a reviewed booking looks unrated; offering the
    // prompt then would open the sheet at a default 5 and overwrite the real
    // rating on submit.
    final reviewsLoaded = myReviewsAsync.hasValue;
    final reviewsFailed = myReviewsAsync.hasError;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.myBookings)),
      body: bookingsAsync.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => PremiumEmptyState(
          art: GenieKind.error,
          icon: Icons.error_outline,
          title: l10n.error,
          message: appErrorText(context, e),
          actionLabel: l10n.retry,
          onAction: () {
            ref.invalidate(myServiceBookingsProvider);
            ref.invalidate(myServiceReviewsProvider);
          },
        ),
        data: (bookings) {
          if (bookings.isEmpty) {
            return PremiumEmptyState(
              art: GenieKind.bookings,
              icon: Icons.event_busy_outlined,
              title: l10n.noBookingsYet,
              message: '',
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(myServiceBookingsProvider),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: bookings.length,
              itemBuilder: (context, index) {
                final booking = bookings[index];
                final myReview =
                    myReviews[serviceReviewKey(
                      booking.categoryType.name,
                      booking.providerId,
                    )];
                return AnimatedFadeIn(
                  delay: Duration(milliseconds: index * 50),
                  child: _BookingCard(
                    booking: booking,
                    myReview: myReview,
                    reviewsLoaded: reviewsLoaded,
                    reviewsFailed: reviewsFailed,
                    onRetryReviews: () =>
                        ref.invalidate(myServiceReviewsProvider),
                    onCancel: () => _cancelBooking(context, ref, booking),
                    onRate: () => _rateProvider(context, booking, myReview),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _BookingCard extends StatelessWidget {
  const _BookingCard({
    required this.booking,
    required this.onCancel,
    required this.onRate,
    required this.reviewsLoaded,
    required this.reviewsFailed,
    required this.onRetryReviews,
    this.myReview,
  });

  final ServiceBooking booking;
  final ServiceReview? myReview;
  final bool reviewsLoaded;
  final bool reviewsFailed;
  final VoidCallback onRetryReviews;
  final VoidCallback onCancel;
  final VoidCallback onRate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    final statusColor = switch (booking.status) {
      BookingStatus.pending => AppColors.warningLight,
      BookingStatus.confirmed => AppColors.infoLight,
      BookingStatus.inProgress => AppColors.brandPurple,
      BookingStatus.completed => AppColors.successLight,
      BookingStatus.cancelled => theme.colorScheme.error,
    };
    final statusLabel = switch (booking.status) {
      BookingStatus.pending => l10n.pending,
      BookingStatus.confirmed => l10n.confirmed,
      BookingStatus.inProgress => l10n.inProgress,
      BookingStatus.completed => l10n.completed,
      BookingStatus.cancelled => l10n.cancelled,
    };

    final price = booking.finalPrice ?? booking.estimatedPrice;
    final dateStr =
        '${booking.scheduledDate.day.toString().padLeft(2, '0')}/'
        '${booking.scheduledDate.month.toString().padLeft(2, '0')}/'
        '${booking.scheduledDate.year}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    booking.providerName.isNotEmpty
                        ? booking.providerName
                        : booking.categoryType.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Text(
                    statusLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                dateStr,
                if (booking.scheduledTime.isNotEmpty) booking.scheduledTime,
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              price != null
                  ? '${formatMoney(price)} ${l10n.currencySymbol}'
                  : l10n.bookingQuotePending,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.brandPurple,
              ),
            ),
            if (booking.status == BookingStatus.pending) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: onCancel,
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  child: Text(l10n.cancel),
                ),
              ),
            ],
            if (booking.status == BookingStatus.completed) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: !reviewsLoaded
                    ? (reviewsFailed
                          ? TextButton.icon(
                              onPressed: onRetryReviews,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: Text(l10n.retry),
                            )
                          : const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ))
                    : myReview == null
                    ? FilledButton.tonalIcon(
                        onPressed: onRate,
                        icon: const Icon(Icons.star_rounded, size: 18),
                        label: Text(l10n.rateProvider),
                      )
                    : TextButton.icon(
                        onPressed: onRate,
                        icon: RatingStars(rating: myReview!.rating, size: 16),
                        label: Text(l10n.edit),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
