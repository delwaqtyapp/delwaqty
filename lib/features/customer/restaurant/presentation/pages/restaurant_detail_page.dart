import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/rating_stars.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/delivery_info.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_badge.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_share_sheet.dart'
    show storeShareLink;
import 'package:delwaqty/features/customer/commerce/presentation/widgets/share_merchant_button.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/branch.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/working_hours.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/open_status_badge.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/restaurant_settings.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/working_hours_card.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/branch_selector_sheet.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/service_type_chips.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/offer_banner_card.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/inline_retry_notice.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/shared/widgets/section_header.dart';
import 'package:delwaqty/shared/widgets/adaptive_tile_wrap.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/skeleton_loader.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';

final _merchantProvider = FutureProvider.family<Merchant?, String>((
  ref,
  id,
) async {
  final repo = ref.watch(merchantRepositoryProvider);
  return repo.getMerchantById(id);
});

final _branchesProvider = FutureProvider.family<List<Branch>, String>((
  ref,
  merchantId,
) async {
  final repo = ref.watch(branchRepositoryProvider);
  return repo.getBranches(merchantId);
});

final _hoursProvider = FutureProvider.family<List<WorkingHours>, String>((
  ref,
  merchantId,
) async {
  final repo = ref.watch(workingHoursRepositoryProvider);
  return repo.getHours(merchantId);
});

final _settingsProvider = FutureProvider.family<RestaurantSettings?, String>((
  ref,
  merchantId,
) async {
  final repo = ref.watch(restaurantSettingsRepositoryProvider);
  return repo.getSettings(merchantId);
});

final _offersProvider = FutureProvider.family<List<Offer>, String>((
  ref,
  merchantId,
) async {
  final repo = ref.watch(offerRepositoryProvider);
  return repo.getActiveOffers(merchantId);
});

class RestaurantDetailPage extends ConsumerStatefulWidget {
  const RestaurantDetailPage({super.key, required this.merchantId});

  final String merchantId;

  @override
  ConsumerState<RestaurantDetailPage> createState() =>
      _RestaurantDetailPageState();
}

class _RestaurantDetailPageState extends ConsumerState<RestaurantDetailPage> {
  Key _refreshKey = UniqueKey();
  Branch? _selectedBranch;

  Future<void> _onRefresh() async {
    setState(() => _refreshKey = UniqueKey());
    ref.invalidate(_merchantProvider(widget.merchantId));
    ref.invalidate(_branchesProvider(widget.merchantId));
    ref.invalidate(_hoursProvider(widget.merchantId));
    ref.invalidate(_settingsProvider(widget.merchantId));
    ref.invalidate(_offersProvider(widget.merchantId));
  }

  /// Lavender glass in light mode, soft warm plum tint in dark mode — never
  /// black — for the small rows and tiles on this page.
  BoxDecoration _glassRowDecoration(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    return BoxDecoration(
      color: isDark
          ? AppColors.brandPurpleDeep.withValues(alpha: 0.22)
          : AppColors.brandLavender.withValues(alpha: 0.55),
      borderRadius: AppSpacing.borderRadiusLg,
      border: Border.all(
        color: AppColors.brandViolet.withValues(alpha: isDark ? 0.35 : 0.25),
      ),
    );
  }

  /// Translucent circular chip behind a hero icon button, so the icon stays
  /// legible over the photo in sunlight and at night.
  Widget _heroGlassButton(ThemeData theme, Widget child) {
    return Container(
      width: AppSpacing.d40,
      height: AppSpacing.d40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: theme.colorScheme.surface.withValues(alpha: 0.72),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.12),
        ),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final merchantAsync = ref.watch(_merchantProvider(widget.merchantId));

    return Scaffold(
      body: merchantAsync.when(
        data: (merchant) {
          if (merchant == null) {
            return Center(
              child: PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.restaurant_outlined,
                title: l10n.error,
                message: l10n.noData,
              ),
            );
          }
          return _buildBody(context, l10n, theme, merchant);
        },
        loading: () => const RestaurantDetailSkeleton(),
        // The message names what failed. "Error loading data" for a socket
        // that never answered is the same dead end the spinner was: the
        // customer cannot tell a slow connection from a broken store.
        error: (error, _) => Center(
          child: ErrorState(
            art: GenieKind.error,
            message: appErrorMessage(l10n, error),
            onRetry: _onRefresh,
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    Merchant merchant,
  ) {
    final settingsAsync = ref.watch(_settingsProvider(widget.merchantId));
    final branchesAsync = ref.watch(_branchesProvider(widget.merchantId));
    final hoursAsync = ref.watch(_hoursProvider(widget.merchantId));
    final offersAsync = ref.watch(_offersProvider(widget.merchantId));

    // The badge combines the manual flag with the weekly schedule
    // (overnight windows included) and refreshes itself across boundaries;
    // see OpenStatusBadge. While hours load, the manual flag decides.
    final hours = hoursAsync.value ?? const <WorkingHours>[];

    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: AppColors.brandPurple,
      backgroundColor: theme.colorScheme.surface,
      child: CustomScrollView(
        key: _refreshKey,
        slivers: [
          _buildHeroImage(context, theme, merchant),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screenHorizontalPadding,
                vertical: AppSpacing.screenVerticalPadding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 100),
                    child: _buildHeader(theme, l10n, merchant, hours),
                  ),
                  const SizedBox(height: AppSpacing.d16),
                  settingsAsync.when(
                    data: (settings) {
                      if (settings == null) return const SizedBox.shrink();
                      return AnimatedFadeIn(
                        delay: const Duration(milliseconds: 200),
                        child: ServiceTypeChips(settings: settings),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (error, _) => InlineRetryNotice(
                      message: appErrorMessage(l10n, error),
                      onRetry: () =>
                          ref.invalidate(_settingsProvider(widget.merchantId)),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.d16),
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 250),
                    child: _buildDeliverySummary(theme, l10n, merchant),
                  ),
                  const SizedBox(height: AppSpacing.d20),
                  branchesAsync.when(
                    data: (branches) {
                      if (branches.isEmpty) return const SizedBox.shrink();
                      if (_selectedBranch == null && branches.isNotEmpty) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted)
                            setState(() => _selectedBranch = branches.first);
                        });
                      }
                      return AnimatedFadeIn(
                        delay: const Duration(milliseconds: 300),
                        child: _buildBranchSection(
                          context,
                          l10n,
                          theme,
                          branches,
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (error, _) => InlineRetryNotice(
                      message: appErrorMessage(l10n, error),
                      onRetry: () =>
                          ref.invalidate(_branchesProvider(widget.merchantId)),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.d16),
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 350),
                    child: hoursAsync.when(
                      data: (hours) {
                        if (hours.isEmpty) return const SizedBox.shrink();
                        return WorkingHoursCard(hours: hours);
                      },
                      loading: () =>
                          const SizedBox(height: 60, child: ShimmerCard()),
                      error: (error, _) => InlineRetryNotice(
                        message: appErrorMessage(l10n, error),
                        onRetry: () =>
                            ref.invalidate(_hoursProvider(widget.merchantId)),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.d20),
                  offersAsync.when(
                    data: (offers) {
                      if (offers.isEmpty) return const SizedBox.shrink();
                      return AnimatedFadeIn(
                        delay: const Duration(milliseconds: 400),
                        child: Column(
                          children: [
                            SectionHeader(
                              title: l10n.activeOffers,
                              actionLabel: l10n.viewAll,
                              onAction: () => context.push(
                                '/restaurant/${widget.merchantId}/offers',
                              ),
                            ),
                            const SizedBox(height: AppSpacing.d8),
                            SizedBox(
                              height: 100,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: offers.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: AppSpacing.d12),
                                itemBuilder: (context, index) =>
                                    OfferBannerCard(offer: offers[index]),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (error, _) => InlineRetryNotice(
                      message: appErrorMessage(l10n, error),
                      onRetry: () =>
                          ref.invalidate(_offersProvider(widget.merchantId)),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.d20),
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 450),
                    child: _buildQuickActions(context, l10n, theme),
                  ),
                  const SizedBox(height: AppSpacing.d20),
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 500),
                    child: _buildDeliveryZonesSection(context, l10n),
                  ),
                  const SizedBox(height: AppSpacing.d20),
                  AnimatedFadeIn(
                    delay: const Duration(milliseconds: 550),
                    child: _buildContactSection(
                      l10n,
                      theme,
                      merchant,
                      _selectedBranch,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Delivery summary: the merchant's real delivery time
  /// (merchants.delivery_time_min) plus the fee and minimum order from
  /// the existing widget. 30-40 is only the fallback when the merchant
  /// sets none (null or zero).
  Widget _buildDeliverySummary(
    ThemeData theme,
    AppLocalizations l10n,
    Merchant merchant,
  ) {
    // The merchant's real delivery time; 30-40 only when the merchant
    // sets none (null or zero).
    final deliveryMinutes = merchant.estimatedDeliveryMinutes;
    final timeText = deliveryMinutes != null && deliveryMinutes > 0
        ? '$deliveryMinutes ${l10n.minutesShort}'
        : '30-40 ${l10n.minutesShort}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.access_time,
              size: AppSpacing.d16,
              color: AppColors.brandPurple,
            ),
            const SizedBox(width: AppSpacing.d4),
            Text(
              timeText,
              style: AppTextStyles.bodyMedium.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.d8),
        DeliveryInfo(
          deliveryFee: merchant.deliveryFee,
          minimumOrder: merchant.minimumOrder,
        ),
      ],
    );
  }

  Widget _headerImagePlaceholder(ThemeData theme) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            AppColors.brandViolet,
            AppColors.brandPurple,
            AppColors.brandPurpleDeep,
          ],
        ),
      ),
      child: Icon(
        Icons.restaurant_rounded,
        size: AppSpacing.d80,
        color: theme.colorScheme.onPrimary.withValues(alpha: 0.35),
      ),
    );
  }

  Widget _buildHeroImage(
    BuildContext context,
    ThemeData theme,
    Merchant merchant,
  ) {
    final titleFontSize = AppTextStyles.headlineSmall.fontSize!;
    final titleScale =
        MediaQuery.textScalerOf(context).scale(titleFontSize) / titleFontSize;
    final expandedHeight = titleScale <= 2.0
        ? 240.0
        : 240.0 + (titleScale - 2.0) * 80.0;

    return SliverAppBar(
      expandedHeight: expandedHeight,
      pinned: true,
      leading: _heroGlassButton(
        theme,
        IconButton(
          tooltip: AppLocalizations.of(context).back,
          padding: EdgeInsets.zero,
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: () => context.pop(),
        ),
      ),
      actions: [
        _heroGlassButton(
          theme,
          IconButton(
            tooltip: AppLocalizations.of(context).reviews,
            padding: EdgeInsets.zero,
            // A gold star in the app bar reads as the shop's score, and this
            // button opens the reviews. The only star left on the screen is
            // the rating row, which carries the number (19 Dec founder
            // report).
            icon: Icon(
              Icons.rate_review_outlined,
              color: theme.colorScheme.onSurface,
              size: AppSpacing.d24,
            ),
            onPressed: () =>
                context.push('/restaurant/${widget.merchantId}/reviews'),
          ),
        ),
        ShareMerchantButton(merchant: merchant),
        // The actions sit flush against the end edge, so the cart was the
        // one control whose glyph ran off the frame (19 Dec founder report).
        Padding(
          padding: const EdgeInsetsDirectional.only(end: AppSpacing.d8),
          child: CartBadge(onTap: () => context.push('/market/cart')),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        background: Hero(
          tag: 'merchant-${merchant.id}',
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (merchant.imageUrl != null)
                Image.network(
                  merchant.imageUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _headerImagePlaceholder(theme),
                )
              else
                _headerImagePlaceholder(theme),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      AppColors.brandPurpleDeep.withValues(alpha: 0.55),
                    ],
                  ),
                ),
              ),
              // The name is drawn on the cover photo, so it needs a ground of
              // its own: the brand tint above is the design, not a guarantee,
              // and on a light cover the white name disappeared (19 Dec
              // founder report). Bottom-weighted scrim, from the theme's own
              // scrim colour, transparent where there is no text to protect.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      theme.colorScheme.scrim.withValues(alpha: 0.72),
                    ],
                    // 0.25, not 0.45. At 0.45 the scrim only reached the
                    // name's first line at about 0.35 alpha, which over a
                    // white photo leaves the small verified line under the
                    // name near 2.5:1 - the same defect one size down. The
                    // darkening starts where the text block starts.
                    stops: const [0.25, 1.0],
                  ),
                ),
              ),
              Positioned(
                bottom: AppSpacing.d16,
                left: AppSpacing.d16,
                right: AppSpacing.d16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      merchant.name,
                      key: const ValueKey('restaurant-hero-title'),
                      style: AppTextStyles.headlineSmall.copyWith(
                        color: theme.colorScheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (merchant.isVerified) ...[
                      const SizedBox(height: AppSpacing.d4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.verified,
                            size: AppSpacing.d16,
                            color: theme.colorScheme.onPrimary,
                          ),
                          const SizedBox(width: AppSpacing.d4),
                          Text(
                            AppLocalizations.of(context).verified,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: theme.colorScheme.onPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    ThemeData theme,
    AppLocalizations l10n,
    Merchant merchant,
    List<WorkingHours> hours,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.d8,
            runSpacing: AppSpacing.d8,
            children: [
              RatingStars(
                rating: merchant.rating,
                showCount: true,
                count: merchant.ratingCount,
              ),
              OpenStatusBadge(manualOpen: merchant.isOpenNow, hours: hours),
            ],
          ),
        ),
        if (merchant.description != null &&
            merchant.description!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.d8),
          Text(
            merchant.description!,
            style: AppTextStyles.bodyMedium.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (merchant.address != null) ...[
          const SizedBox(height: AppSpacing.d8),
          Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                size: AppSpacing.d16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.d4),
              Expanded(
                child: Text(
                  merchant.address!,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildBranchSection(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    List<Branch> branches,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: l10n.branches,
          actionLabel: l10n.viewAll,
          onAction: () => _showBranchSelector(context, branches),
          wrapIfNeeded: true,
        ),
        const SizedBox(height: AppSpacing.d8),
        GestureDetector(
          onTap: () => _showBranchSelector(context, branches),
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.d12),
            decoration: _glassRowDecoration(theme),
            child: Row(
              children: [
                const Icon(
                  Icons.store_outlined,
                  size: AppSpacing.d20,
                  color: AppColors.brandPurple,
                ),
                const SizedBox(width: AppSpacing.d12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _selectedBranch?.name ?? l10n.selectBranch,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_selectedBranch?.address?.trim().isNotEmpty ?? false)
                        Text(
                          _selectedBranch!.address!,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showBranchSelector(BuildContext context, List<Branch> branches) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.d20),
        ),
      ),
      builder: (context) => BranchSelectorSheet(
        branches: branches,
        selectedBranch: _selectedBranch,
        onBranchSelected: (branch) {
          setState(() => _selectedBranch = branch);
          Navigator.pop(context);
        },
      ),
    );
  }

  Widget _buildQuickActions(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final actions = [
      (
        Icons.restaurant_menu_rounded,
        l10n.fullMenu,
        '/restaurant/${widget.merchantId}/menu',
      ),
      (
        Icons.local_offer_outlined,
        l10n.offers,
        '/restaurant/${widget.merchantId}/offers',
      ),
      (
        Icons.star_rounded,
        l10n.rateUs,
        '/restaurant/${widget.merchantId}/reviews',
      ),
      (
        Icons.calendar_today_outlined,
        l10n.reserveATable,
        '/restaurant/${widget.merchantId}/reservation',
      ),
      (
        Icons.photo_library_outlined,
        l10n.gallery,
        '/restaurant/${widget.merchantId}/gallery',
      ),
    ];
    Widget buildAction(IconData icon, String label, String route) {
      final onTap = () => context.push(route);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: label,
            onTap: onTap,
            child: GestureDetector(
              onTap: onTap,
              child: Container(
                width: 52,
                height: 52,
                decoration: _glassRowDecoration(theme).copyWith(
                  borderRadius: BorderRadius.circular(
                    AppSpacing.radiusServiceCard,
                  ),
                ),
                child: Icon(
                  icon,
                  color: AppColors.brandPurple,
                  size: AppSpacing.d24,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.d8),
          ExcludeSemantics(
            child: Text(
              label,
              style: AppTextStyles.labelSmall.copyWith(
                color: theme.colorScheme.onSurface,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }

    Widget buildSingleLastAction(IconData icon, String label, String route) {
      final onTap = () => context.push(route);
      return Semantics(
        button: true,
        label: label,
        onTap: onTap,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.d12),
            decoration: _glassRowDecoration(theme).copyWith(
              borderRadius: BorderRadius.circular(AppSpacing.radiusServiceCard),
            ),
            child: Row(
              children: [
                Icon(icon, color: AppColors.brandPurple, size: AppSpacing.d24),
                const SizedBox(width: AppSpacing.d12),
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      label,
                      style: AppTextStyles.labelSmall.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.details,
          style: AppTextStyles.titleMedium.copyWith(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: AppSpacing.d12),
        // This row is 320dp at 360dp screen width. With 8dp gaps, the
        // per-column widths are 57.6dp for 5, 101.3dp for 3 and 156dp for 2.
        // A 45dp minimum gives 5/3/2 columns at 1x/2x/3x with margin on each.
        AdaptiveTileWrap(
          key: const ValueKey('restaurant-quick-actions-layout'),
          maxColumns: actions.length,
          minTileWidth: 45,
          gap: AppSpacing.d8,
          singleItemLastRowBuilder: (context) {
            final (icon, label, route) = actions.last;
            return buildSingleLastAction(icon, label, route);
          },
          children: actions.map((action) {
            final (icon, label, route) = action;
            return buildAction(icon, label, route);
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildDeliveryZonesSection(
    BuildContext context,
    AppLocalizations l10n,
  ) {
    // A failed zones fetch stays silent: nothing here may claim an
    // availability nobody verified. No active zones: the card's
    // banner alone, with no orphan "delivery zones" header over it
    // promising a list that is not there; the banner states that
    // delivery is available and the fee and time appear at
    // checkout. Loading keeps the shell so the layout does not jump
    // when zones arrive.
    final zones = ref.watch(deliveryZonesProvider(widget.merchantId));
    if (zones.hasError) {
      return const SizedBox.shrink();
    }
    if (zones.hasValue && zones.value!.isEmpty) {
      return GlassCard(child: DeliveryZoneCard(merchantId: widget.merchantId));
    }
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: l10n.deliveryZones),
          const SizedBox(height: AppSpacing.d8),
          DeliveryZoneCard(merchantId: widget.merchantId),
        ],
      ),
    );
  }

  Widget _buildContactSection(
    AppLocalizations l10n,
    ThemeData theme,
    Merchant merchant,
    Branch? selectedBranch,
  ) {
    final branchAddress = selectedBranch?.address?.trim();
    final hasCoordinates =
        selectedBranch?.latitude != null && selectedBranch?.longitude != null;
    final hasAddress = branchAddress != null && branchAddress.isNotEmpty;
    final directionsAvailable =
        selectedBranch != null && (hasCoordinates || hasAddress);
    final directionsValue = hasAddress
        ? branchAddress
        : selectedBranch?.name ?? l10n.selectBranch;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.contactInfo,
          style: AppTextStyles.titleMedium.copyWith(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: AppSpacing.d12),
        _buildContactRow(
          theme,
          Icons.location_on_outlined,
          l10n.directions,
          directionsValue,
          enabled: directionsAvailable,
          semanticHint: directionsAvailable
              ? null
              : l10n.directionsUnavailableReason,
          onTap: directionsAvailable
              ? () => _openDirections(selectedBranch)
              : null,
        ),
        const SizedBox(height: AppSpacing.d8),
        Semantics(
          button: true,
          label: l10n.shareRestaurant,
          child: ExcludeSemantics(
            child: InkWell(
              borderRadius: AppSpacing.borderRadiusLg,
              onTap: () async {
                final text = [
                  merchant.name,
                  if (selectedBranch != null) selectedBranch.name,
                  storeShareLink(merchant.id),
                ].join('\n');
                await SharePlus.instance.share(ShareParams(text: text));
              },
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.d12),
                decoration: _glassRowDecoration(theme),
                child: Row(
                  children: [
                    const Icon(
                      Icons.share_outlined,
                      size: AppSpacing.d20,
                      color: AppColors.brandPurple,
                    ),
                    const SizedBox(width: AppSpacing.d12),
                    Flexible(
                      child: Text(
                        l10n.shareRestaurant,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openDirections(Branch branch) async {
    final latitude = branch.latitude;
    final longitude = branch.longitude;
    final address = branch.address?.trim();
    final query = latitude != null && longitude != null
        ? '$latitude,$longitude'
        : address;
    if (query == null || query.isEmpty) return;

    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': query,
    });
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _buildContactRow(
    ThemeData theme,
    IconData icon,
    String label,
    String value, {
    required bool enabled,
    required String? semanticHint,
    required VoidCallback? onTap,
  }) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: '$label, $value',
      hint: semanticHint,
      child: ExcludeSemantics(
        child: InkWell(
          borderRadius: AppSpacing.borderRadiusLg,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.d12),
            decoration: _glassRowDecoration(theme),
            child: Row(
              children: [
                Icon(icon, size: AppSpacing.d20, color: AppColors.brandPurple),
                const SizedBox(width: AppSpacing.d12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: AppTextStyles.labelMedium.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.d4),
                      Text(
                        value,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
