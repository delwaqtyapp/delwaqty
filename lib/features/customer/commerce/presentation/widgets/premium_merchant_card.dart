import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/favorite_button.dart';
import 'package:delwaqty/shared/widgets/pressable_scale.dart';

/// Premium discovery tabs from the Founder-approved image
/// (2026-12-11 16:58 EET): الأعلى تقييماً / الأكثر طلباً / المفضلة as
/// glass pills, the selected one solid purple with a white label.
/// Shared by the home «اكتشف الأفضل» section and the restaurants list
/// so both screens carry the same tabs.
class PremiumDiscoveryTabs extends StatelessWidget {
  const PremiumDiscoveryTabs({
    super.key,
    required this.labels,
    required this.icons,
    required this.selectedIndex,
    required this.onSelected,
    this.overLightMelt = false,
  });

  final List<String> labels;
  final List<IconData> icons;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// True only on the home discovery section, where the tabs sit over
  /// the light-lavender hero melt in both themes. In dark mode the idle
  /// pill then takes the light melt surface with dark ink
  /// (HomeGlass.tabIdleMelt*) instead of the translucent white pill with
  /// lavender ink that is unreadable over the melt (UI HOLD 7630343532).
  /// Everywhere else (restaurants list) the default keeps the existing
  /// dark surface, which already measures 10.10:1.
  final bool overLightMelt;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final meltIdle = dark && overLightMelt;
    final idleTint = meltIdle
        ? HomeGlass.tabIdleMeltTint
        : HomeGlass.tabIdleTint(dark);
    final idleBorder = meltIdle
        ? HomeGlass.tabIdleMeltBorder
        : HomeGlass.premiumCardBorder(dark);
    final idleText = meltIdle
        ? HomeGlass.tabIdleMeltText
        : HomeGlass.tabInactiveText(dark);
    final systemScale = MediaQuery.textScalerOf(context).scale(1);
    final stackedLabels = systemScale >= 1.5;
    final scale = stackedLabels
        ? systemScale
        : systemScale.clamp(1.0, 1.6).toDouble();

    if (!stackedLabels) {
      return SizedBox(
        height: AppSpacing.d44 * scale,
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpacing.d8),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == selectedIndex,
                  label: labels[i],
                  child: PressableScale(
                    onTap: () => onSelected(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.d8,
                      ),
                      decoration: BoxDecoration(
                        gradient: i == selectedIndex
                            ? const LinearGradient(
                                colors: [
                                  HomeGlass.tabSelectedStart,
                                  HomeGlass.tabSelectedEnd,
                                ],
                              )
                            : null,
                        color: i == selectedIndex ? null : idleTint,
                        borderRadius: AppSpacing.borderRadiusPill,
                        border: Border.all(
                          color: i == selectedIndex
                              ? HomeGlass.tabSelectedEnd
                              : idleBorder,
                        ),
                        boxShadow: i == selectedIndex
                            ? [
                                BoxShadow(
                                  color: AppColors.brandPurple.withValues(
                                    alpha: 0.35,
                                  ),
                                  blurRadius: 14,
                                  offset: const Offset(0, 5),
                                ),
                              ]
                            : null,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icons[i],
                                size: AppSpacing.d16,
                                color: i == selectedIndex
                                    ? Colors.white
                                    : idleText,
                              ),
                              const SizedBox(width: AppSpacing.d4),
                              Text(
                                labels[i],
                                maxLines: 1,
                                style: AppTextStyles.labelLarge.copyWith(
                                  color: i == selectedIndex
                                      ? Colors.white
                                      : idleText,
                                  fontWeight: i == selectedIndex
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    const gap = AppSpacing.d8;
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        alignment: WrapAlignment.center,
        spacing: gap,
        runSpacing: gap,
        children: List.generate(labels.length, (i) {
          final selected = i == selectedIndex;
          final color = selected ? Colors.white : idleText;
          return SizedBox(
            width: constraints.maxWidth,
            child: Semantics(
              button: true,
              selected: selected,
              label: labels[i],
              child: PressableScale(
                onTap: () => onSelected(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  constraints: BoxConstraints(
                    minHeight: AppSpacing.d44 * scale,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.d8,
                    vertical: AppSpacing.d4,
                  ),
                  decoration: BoxDecoration(
                    gradient: selected
                        ? const LinearGradient(
                            colors: [
                              HomeGlass.tabSelectedStart,
                              HomeGlass.tabSelectedEnd,
                            ],
                          )
                        : null,
                    color: selected ? null : idleTint,
                    borderRadius: AppSpacing.borderRadiusPill,
                    border: Border.all(
                      color: selected ? HomeGlass.tabSelectedEnd : idleBorder,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icons[i],
                        size: AppSpacing.d16 * scale,
                        color: color,
                      ),
                      const SizedBox(height: AppSpacing.d4),
                      Text(
                        labels[i],
                        softWrap: true,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.labelLarge.copyWith(
                          color: color,
                          fontWeight: selected
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Premium merchant card from the Founder-approved image
/// (2026-12-11 16:58 EET): photo, heart on the photo, rating chip,
/// name, cuisine/type line and a lavender delivery time/fee bar.
///
/// Data-driven only: the ribbon renders only when [ribbonLabel] is
/// supplied from a real field (featured/verified -- the merchant data
/// carries no discount, so no discount is ever invented), the rating
/// chip only when [rating] is above zero, and each delivery-bar
/// segment only when its label exists.
///
/// [vertical] is the home two-column shape (photo on top); the
/// default horizontal shape is the restaurants-list row.
class PremiumMerchantCard extends StatelessWidget {
  const PremiumMerchantCard({
    super.key,
    required this.name,
    required this.typeLabel,
    required this.emoji,
    required this.color,
    required this.open,
    required this.openLabel,
    required this.rating,
    required this.ratingCount,
    required this.onTap,
    this.imageUrl,
    this.favoriteId,
    this.ribbonLabel,
    this.deliveryLabel,
    this.feeLabel,
    this.metaLabel,
    this.vertical = false,
  });

  final String name;
  final String typeLabel;
  final String emoji;
  final Color color;
  final bool open;
  final String openLabel;
  final double rating;
  final int ratingCount;
  final VoidCallback onTap;
  final String? imageUrl;
  final String? favoriteId;
  final String? ribbonLabel;
  final String? deliveryLabel;
  final String? feeLabel;
  final String? metaLabel;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PressableScale(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: HomeGlass.premiumCardSurface(dark),
          borderRadius: AppSpacing.borderRadiusXxl,
          border: Border.all(color: HomeGlass.premiumCardBorder(dark)),
          boxShadow: [
            BoxShadow(
              color: AppColors.brandPurple.withValues(
                alpha: dark ? 0.28 : 0.12,
              ),
              blurRadius: 22,
              offset: const Offset(0, 9),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: AppSpacing.borderRadiusXxl,
          child: vertical
              ? _vertical(context, dark)
              : _horizontal(context, dark),
        ),
      ),
    );
  }

  Widget _horizontal(BuildContext context, bool dark) {
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.d12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _photo(context, dark, width: 112, height: 112),
              const SizedBox(width: AppSpacing.d12),
              Expanded(child: _details(context, dark)),
            ],
          ),
        ),
        if (ribbonLabel != null) _ribbon(context),
      ],
    );
  }

  Widget _vertical(BuildContext context, bool dark) {
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(aspectRatio: 16 / 10, child: _photo(context, dark)),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.d12),
              child: _details(context, dark),
            ),
          ],
        ),
        if (ribbonLabel != null) _ribbon(context),
      ],
    );
  }

  Widget _details(BuildContext context, bool dark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.titleMedium.copyWith(
            color: HomeGlass.premiumCardText(dark),
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: AppSpacing.d4),
        Row(
          children: [
            Flexible(
              child: Text(
                typeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodySmall.copyWith(
                  color: HomeGlass.premiumCardMuted(dark),
                ),
              ),
            ),
            if (rating > 0) ...[
              const SizedBox(width: AppSpacing.d8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: _ratingChip(context),
                ),
              ),
            ],
          ],
        ),
        if (deliveryLabel != null || feeLabel != null || metaLabel != null) ...[
          const SizedBox(height: AppSpacing.d12),
          _deliveryBar(context, dark),
        ],
      ],
    );
  }

  Widget _photo(
    BuildContext context,
    bool dark, {
    double? width,
    double? height,
  }) {
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: vertical ? BorderRadius.zero : AppSpacing.borderRadiusXl,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (imageUrl != null && imageUrl!.trim().isNotEmpty)
              Image.network(
                imageUrl!.trim(),
                fit: BoxFit.cover,
                cacheWidth: 360,
                errorBuilder: (_, _, _) => _photoFallback(context),
              )
            else
              _photoFallback(context),
            PositionedDirectional(
              start: AppSpacing.d8,
              bottom: AppSpacing.d8,
              child: _statusChip(context, dark),
            ),
            if (favoriteId != null)
              PositionedDirectional(
                end: AppSpacing.d8,
                top: AppSpacing.d8,
                child: Container(
                  width: AppSpacing.d36,
                  height: AppSpacing.d36,
                  decoration: BoxDecoration(
                    color: HomeGlass.premiumCardSurface(dark),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Center(
                    child: FavoriteButton(
                      targetId: favoriteId!,
                      type: FavoriteType.merchant,
                      size: AppSpacing.d20,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _photoFallback(BuildContext context) {
    // Visual defect 3 (2026-12-16): the old 0.55 -> 0.15 wash
    // dissolved into the page background, so a photo-less card read
    // as dead space. A fuller three-stop gradient in the merchant's
    // own colour, a soft glass highlight and a larger glyph make the
    // card read as filled; identity unchanged (colour + emoji).
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            color.withValues(alpha: 0.95),
            color.withValues(alpha: 0.65),
            color.withValues(alpha: 0.40),
          ],
          stops: const [0, 0.55, 1],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PositionedDirectional(
            top: -AppSpacing.d24,
            end: -AppSpacing.d24,
            child: Container(
              width: AppSpacing.d80,
              height: AppSpacing.d80,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Center(child: Text(emoji, style: AppTextStyles.displayMedium)),
        ],
      ),
    );
  }

  Widget _statusChip(BuildContext context, bool dark) {
    final dot = open ? AppColors.successLight : AppColors.errorLight;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.d8,
        vertical: AppSpacing.d4,
      ),
      decoration: BoxDecoration(
        color: HomeGlass.premiumCardSurface(dark),
        borderRadius: AppSpacing.borderRadiusPill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.d4),
          Text(
            openLabel,
            style: AppTextStyles.labelXSmall.copyWith(
              color: HomeGlass.premiumCardText(dark),
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ratingChip(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.d8,
        vertical: AppSpacing.d4,
      ),
      decoration: const BoxDecoration(
        color: HomeGlass.ratingChipTint,
        borderRadius: AppSpacing.borderRadiusPill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.star_rounded,
            size: AppSpacing.d16,
            color: AppColors.rating,
          ),
          const SizedBox(width: AppSpacing.d4),
          Text(
            ratingCount > 0
                ? '${rating.toStringAsFixed(1)} ($ratingCount)'
                : rating.toStringAsFixed(1),
            style: AppTextStyles.labelMedium.copyWith(
              color: HomeGlass.dayInk,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ribbon(BuildContext context) {
    return PositionedDirectional(
      top: AppSpacing.d12,
      end: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.d12,
          vertical: AppSpacing.d4,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [HomeGlass.ribbonStart, HomeGlass.ribbonEnd],
          ),
          borderRadius: BorderRadiusDirectional.only(
            topStart: Radius.circular(AppSpacing.radiusPill),
            bottomStart: Radius.circular(AppSpacing.radiusPill),
          ),
        ),
        child: Text(
          ribbonLabel!,
          style: AppTextStyles.labelMedium.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _deliveryBar(BuildContext context, bool dark) {
    final segments = <(IconData, String)>[
      if (deliveryLabel != null)
        (Icons.delivery_dining_rounded, deliveryLabel!),
      if (feeLabel != null) (Icons.payments_rounded, feeLabel!),
      if (metaLabel != null) (Icons.place_rounded, metaLabel!),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.d12,
        vertical: AppSpacing.d8,
      ),
      decoration: BoxDecoration(
        color: HomeGlass.deliveryBarTint(dark),
        borderRadius: AppSpacing.borderRadiusPill,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < segments.length; i++) ...[
              if (i > 0)
                Container(
                  width: 1,
                  height: AppSpacing.d16,
                  margin: const EdgeInsets.symmetric(horizontal: AppSpacing.d8),
                  color: HomeGlass.premiumCardBorder(dark),
                ),
              Icon(
                segments[i].$1,
                size: AppSpacing.d16,
                color: dark ? AppColors.brandVioletDark : AppColors.brandPurple,
              ),
              const SizedBox(width: AppSpacing.d4),
              Text(
                segments[i].$2,
                maxLines: 1,
                style: AppTextStyles.labelMedium.copyWith(
                  color: HomeGlass.premiumCardText(dark),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
