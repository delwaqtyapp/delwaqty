import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/core/utils/money_format.dart';

final _offersProvider = FutureProvider.family<List<Offer>, String>((
  ref,
  merchantId,
) async {
  final repo = ref.watch(offerRepositoryProvider);
  return repo.getActiveOffers(merchantId);
});

class RestaurantOffersPage extends ConsumerWidget {
  const RestaurantOffersPage({super.key, required this.merchantId});

  final String merchantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final offersAsync = ref.watch(_offersProvider(merchantId));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.activeOffers)),
      body: offersAsync.when(
        data: (offers) {
          if (offers.isEmpty) {
            return Center(
              child: PremiumEmptyState(
                art: GenieKind.offers,
                icon: Icons.local_offer_outlined,
                title: l10n.noOffersAvailable,
                message: l10n.nearbyEmptyHint,
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(_offersProvider(merchantId)),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: offers.length,
              itemBuilder: (context, index) {
                final offer = offers[index];
                return AnimatedFadeIn(
                  delay: Duration(milliseconds: index * 80),
                  child: _OfferCard(offer: offer),
                );
              },
            ),
          );
        },
        loading: () => ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: 4,
          itemBuilder: (_, _) => const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: ShimmerCard(),
          ),
        ),
        // A bounded read that ends here has to end somewhere the customer can
        // act: the timeout is only a shorter wait if the screen is a dead end.
        error: (_, _) => Center(
          child: ErrorState(
            art: GenieKind.error,
            message: l10n.errorLoading,
            onRetry: () => ref.invalidate(_offersProvider(merchantId)),
          ),
        ),
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer});

  final Offer offer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    // Three types, three answers. A bogo offer carries discountValue 0 because
    // it has no money value, and the old money fallback happily formatted the
    // zero: a zero-money discount on a buy-one-get-one. A branch that prints
    // no amount is the honest fix; a branch that prints a number it was never
    // given is the bug. Fixed offers keep their amount, in the locale's own
    // currency string.
    final discountText = switch (offer.discountType) {
      'percentage' => l10n.percentageOff(
        offer.discountValue.toStringAsFixed(0),
      ),
      'fixed' => l10n.fixedOff(formatMoney(offer.discountValue), l10n.egp),
      _ => l10n.benefitOffer,
    };

    final isExpired =
        offer.expiresAt != null && offer.expiresAt!.isBefore(DateTime.now());

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.5,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isExpired
                ? theme.colorScheme.outline.withValues(alpha: 0.2)
                : theme.colorScheme.primary.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isExpired
                      ? [Colors.grey.shade300, Colors.grey.shade200]
                      : [
                          theme.colorScheme.primary,
                          theme.colorScheme.primary.withValues(alpha: 0.8),
                        ],
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.local_offer_rounded,
                    color: Colors.white.withValues(alpha: 0.9),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    discountText,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (isExpired) ...[
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        l10n.offerExpired,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offer.title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (offer.description != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      offer.description!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      if (offer.minimumOrder > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.shopping_cart_outlined,
                              size: 14,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                l10n.minOrderRequired(
                                  formatMoney(offer.minimumOrder),
                                  l10n.egp,
                                ),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      if (offer.expiresAt != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.schedule_outlined,
                              size: 14,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                l10n.validUntil(_formatDate(offer.expiresAt!)),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }
}
