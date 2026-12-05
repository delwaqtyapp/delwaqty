// WeeklyMarketSection — the home-screen weekly-market strip (migration 754).
// Inserted as a SliverToBoxAdapter between the promo carousel and the
// discovery section (home_page.dart) — empty space only, no existing sliver
// is touched. Hides itself (SizedBox.shrink) when loading fails or when
// there is no market this week, so the home never shows an error state.
//
// Target path: lib/features/customer/home/presentation/widgets/weekly_market_section.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/home/domain/entities/weekly_market_offer.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/weekly_market_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';

class WeeklyMarketSection extends ConsumerWidget {
  const WeeklyMarketSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final marketAsync = ref.watch(weeklyMarketOffersProvider);

    return marketAsync.when(
      data: (offers) {
        if (offers.isEmpty) return const SizedBox.shrink();
        final first = offers.first;
        final dateText =
            '${first.marketDate.day.toString().padLeft(2, '0')}/${first.marketDate.month.toString().padLeft(2, '0')}/${first.marketDate.year}';
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    l10n.weeklyMarket,
                    style: AppTextStyles.titleMedium,
                  ),
                  if (first.isLive) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        l10n.weeklyMarketLive,
                        style: AppTextStyles.labelSmall.copyWith(
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  TextButton(
                    onPressed: () => context.push('/weekly-market'),
                    child: Text(
                      l10n.viewAllWeeklyMarket,
                      style: AppTextStyles.labelLarge.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                l10n.weeklyMarketSubtitle(dateText),
                style: AppTextStyles.bodySmall.copyWith(
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 172,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: offers.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final item = offers[index];
                    return _WeeklyMarketCard(item: item);
                  },
                ),
              ),
            ],
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsetsDirectional.fromSTEB(16, 14, 16, 0),
        child: ShimmerBox(height: 172),
      ),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

class _WeeklyMarketCard extends StatelessWidget {
  const _WeeklyMarketCard({required this.item});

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
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          width: 188,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  discountText,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: Theme.of(context).colorScheme.onPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                offer.title,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                item.merchantName,
                style: AppTextStyles.bodySmall.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (offer.minimumOrder > 0) ...[
                const SizedBox(height: 4),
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
      ),
    );
  }
}
