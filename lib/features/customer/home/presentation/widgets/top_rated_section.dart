// Top-rated merchants in your area («الأعلى تقييماً في منطقتك»).
// A horizontal strip of the best merchants around the customer, ranked by
// topRatedMerchantsProvider (real delivered-order reviews only — never the
// stored merchants.rating column, so the V1-047 fake 5.0 cannot enter).
// The section hides entirely when the list is empty, the position is unknown,
// or the RPC errors: no empty-state noise, no fake content, no crash path.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/premium_card.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';

class TopRatedSection extends ConsumerWidget {
  const TopRatedSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final topRated = ref.watch(topRatedMerchantsProvider);
    return topRated.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => const _TopRatedShimmer(),
      error: (_, _) => const SizedBox.shrink(),
      data: (merchants) {
        if (merchants.isEmpty) return const SizedBox.shrink();
        return AnimatedFadeIn(
          delay: const Duration(milliseconds: 280),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  l10n.topRatedInYourArea,
                  style: AppTextStyles.labelLarge.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 218,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: merchants.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) => _TopRatedCard(
                    merchant: merchants[index],
                    rank: index + 1,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TopRatedShimmer extends StatelessWidget {
  const _TopRatedShimmer();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 14),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: ShimmerBox(width: 180, height: 20, borderRadius: 8),
        ),
        SizedBox(height: 10),
        SizedBox(
          height: 218,
          child: Row(
            children: [
              SizedBox(width: 16),
              ShimmerCard(width: 200, height: 218),
              SizedBox(width: 12),
              ShimmerCard(width: 200, height: 218),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopRatedCard extends StatelessWidget {
  const _TopRatedCard({required this.merchant, required this.rank});

  final TopRatedMerchant merchant;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final distance = formatDistance(merchant.distanceKm);
    return PremiumCard(
      onTap: () => context.push('/market/merchant/${merchant.id}'),
      radius: 22,
      color: context.colorScheme.surfaceContainerLowest,
      borderColor: context.colorScheme.outlineVariant.withValues(alpha: 0.15),
      child: SizedBox(
        width: 200,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(22),
                  ),
                  child: merchant.imageUrl != null
                      ? Image.network(
                          merchant.imageUrl!,
                          width: 200,
                          height: 104,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              _imageFallback(context),
                        )
                      : _imageFallback(context),
                ),
                PositionedDirectional(
                  top: 8,
                  start: 8,
                  child: _RankBadge(rank: rank),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    merchant.name,
                    style: context.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.rating.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: 14,
                              color: AppColors.rating,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              merchant.rating.toStringAsFixed(1),
                              style: context.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '(${merchant.reviewCount})',
                              style: context.textTheme.bodySmall?.copyWith(
                                color: context.colorScheme.onSurfaceVariant,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      _StatusPill(
                        open: merchant.isOpen,
                        label: merchant.isOpen ? l10n.open : l10n.closed,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 14,
                        color: AppColors.brandPurple,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        distance.meters
                            ? l10n.homeDistanceMeters(distance.value)
                            : l10n.homeDistanceKm(distance.value),
                        style: context.textTheme.bodySmall?.copyWith(
                          color: context.colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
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

  Widget _imageFallback(BuildContext context) {
    return Container(
      width: 200,
      height: 104,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            AppColors.brandPurple.withValues(alpha: 0.55),
            AppColors.brandPurple.withValues(alpha: 0.15),
          ],
        ),
      ),
      child: const Center(
        child: Icon(
          Icons.storefront_rounded,
          size: 44,
          color: AppColors.brandPurple,
        ),
      ),
    );
  }
}

// Rank badge: #1 in the rating colour, #2/#3 in the brand colours, the rest
// on the neutral surface. AppColors only — no raw colours (design_guard).
class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    if (rank == 1) {
      bg = AppColors.rating;
      fg = Colors.white;
    } else if (rank == 2) {
      bg = AppColors.brandPurple;
      fg = Colors.white;
    } else if (rank == 3) {
      bg = AppColors.brandPurpleDeep;
      fg = Colors.white;
    } else {
      bg = context.colorScheme.surfaceContainerHighest;
      fg = context.colorScheme.onSurface;
    }
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Center(
        child: Text(
          '$rank',
          style: AppTextStyles.labelMedium.copyWith(
            fontSize: 13,
            color: fg,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

// Same shape as the home page's _StatusBadge (dot + label), local copy
// because that one is private to home_page.dart.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.open, required this.label});

  final bool open;
  final String label;

  @override
  Widget build(BuildContext context) {
    final dotColor = open ? AppColors.successLight : AppColors.errorLight;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: dotColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: dotColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTextStyles.labelSmall.copyWith(
              fontSize: 10,
              color: dotColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
