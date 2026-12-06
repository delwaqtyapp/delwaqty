// WeeklyMarketPage — the dedicated weekly-market screen (migration 756).
// Route: /weekly-market (registered in home_module.dart standaloneRoutes).
// Modelled on RestaurantOffersPage (same loading/error/empty patterns,
// same staggered list, same OfferBannerCard discount text).
//
// Target path: lib/features/customer/home/presentation/pages/weekly_market_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/home/domain/entities/weekly_market_offer.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/weekly_market_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_bar.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';

class WeeklyMarketPage extends ConsumerWidget {
  const WeeklyMarketPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final marketAsync = ref.watch(weeklyMarketOffersProvider);

    return Scaffold(
      appBar: DelwaqtyAppBar(
        title: l10n.weeklyMarket,
        centerTitle: true,
      ),
      body: marketAsync.when(
        data: (offers) {
          if (offers.isEmpty) {
            return PremiumEmptyState(
              title: l10n.noWeeklyMarketOffers,
              subtitle: l10n.weeklyMarketEmptyHint,
              art: GenieKind.offers,
              onRefresh: () => ref.invalidate(weeklyMarketOffersProvider),
            );
          }
          final first = offers.first;
          final dateText =
              '${first.marketDate.day.toString().padLeft(2, '0')}/${first.marketDate.month.toString().padLeft(2, '0')}/${first.marketDate.year}';
          return RefreshIndicator(
            onRefresh: () => ref.refresh(weeklyMarketOffersProvider.future),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              itemCount: offers.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      l10n.weeklyMarketSubtitle(dateText),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                final item = offers[index - 1];
                return AnimatedFadeIn(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _WeeklyMarketRow(item: item),
                  ),
                );
              },
            ),
          );
        },
        loading: () => ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          itemCount: 4,
          itemBuilder: (_, _) => const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: ShimmerCard(height: 96),
          ),
        ),
        error: (error, _) => ErrorState(
          art: GenieKind.error,
          message: l10n.errorLoading,
          onRetry: () => ref.invalidate(weeklyMarketOffersProvider),
        ),
      ),
    );
  }
}

class _WeeklyMarketRow extends StatelessWidget {
  const _WeeklyMarketRow({required this.item});

  final WeeklyMarketOffer item;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final offer = item.offer;
    final isPercentage = offer.discountType == 'percentage';
    final discountText = isPercentage
        ? l10n.percentageOff(offer.discountValue.toStringAsFixed(0))
        : l10n.fixedOff(offer.discountValue.toStringAsFixed(0), l10n.egp);

    return GestureDetector(
      onTap: () => context.push('/restaurant/${offer.merchantId}'),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                discountText,
                style: AppTextStyles.labelLarge.copyWith(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offer.title,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.merchantName,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (offer.minimumOrder > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      l10n.minOrderRequired(
                        offer.minimumOrder.toStringAsFixed(0),
                        l10n.egp,
                      ),
                      style: AppTextStyles.bodySmall.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
