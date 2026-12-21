import 'dart:async';

import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/premium_merchant_card.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/presentation/campaign_providers.dart';
import 'package:delwaqty/shared/notifications/notification_channels.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/pressable_scale.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/shared/widgets/scroll_aware_nav.dart';
import 'package:delwaqty/data/repositories/cached_service_booking_repository.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/quick_rating_gate.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_approval_popup.dart';
import 'package:delwaqty/core/utils/money_format.dart';

/// Orders home category tiles by the admin-set [PlatformCategory.sortOrder]
/// first; the fixed [categoryRank] priority only breaks ties (e.g. when
/// every category still carries the default sort order).
@visibleForTesting
int compareHomeCategories(PlatformCategory a, PlatformCategory b) {
  final bySortOrder = a.sortOrder.compareTo(b.sortOrder);
  if (bySortOrder != 0) return bySortOrder;
  return categoryRank('${a.name} ${a.nameAr ?? ''} ${a.nameEn ?? ''}')
      .compareTo(categoryRank('${b.name} ${b.nameAr ?? ''} ${b.nameEn ?? ''}'));
}

final _homeServiceCategoriesProvider = FutureProvider<List<ServiceCategory>>((
  ref,
) async {
  final repo = ref.watch(cachedServiceBookingRepositoryProvider);
  final all = await repo.getCategories();
  final sorted = [...all]
    ..sort(
      (a, b) =>
          serviceCategoryRank(a.type).compareTo(serviceCategoryRank(b.type)),
    );
  return sorted;
});

const _stripHeight = 124.0;
const _tileLabelHeight = 32.0;

/// Scale fixed strip/label heights with the text scale so two-line
/// Arabic tile labels are never cropped vertically.
double _scaledStripHeight(BuildContext context, double base) =>
    base * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.8);

// Category strip tiles: at large text scales a fixed 74dp forces long Arabic
// labels to wrap mid-word. The tile widens with the text scale (bounded) and
// the label font grows slower than the system scale, so words stay whole.
double _scaledTileWidth(BuildContext context) =>
    74.0 * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5);

TextScaler _stripLabelScaler(BuildContext context) => TextScaler.linear(
  MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.4),
);

void _precacheImageUrls(BuildContext context, Iterable<String> urls) {
  for (final url in urls) {
    if (url.isEmpty) continue;
    unawaited(precacheImage(NetworkImage(url), context, onError: (_, _) {}));
  }
}

List<_TileItem> get _allDefaultServiceItems =>
    serviceCategoryPriority.map((t) => _ServiceTile(t)).toList(growable: false);

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final isGuest = authState is AuthGuest;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Theme.of(context).brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: Theme.of(context).brightness == Brightness.dark
            ? Brightness.dark
            : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Stack(
        children: [
          // glass-bg-v2: the landmark photo (pyramids by day, Cairo
          // Tower by night) is the fixed background of the whole home
          // screen; the Scaffold is transparent so it shows through.
          const _HomeBackground(),
          if (!isGuest) const WorkApprovalPopupGate(),
          if (!isGuest) const QuickRatingGate(),
          _precacheSection(context, ref),
          Scaffold(
            backgroundColor: Colors.transparent,
            body: RefreshIndicator(
              onRefresh: () async {
                unawaited(
                  ref.read(userLocationProvider.notifier).refreshQuick(),
                );
                try {
                  await Future.wait([
                    ref.refresh(nearbyMerchantsProvider.future),
                    ref.refresh(activeCategoriesProvider.future),
                    ref.refresh(discoveryEntriesProvider.future),
                    ref.refresh(activeCampaignsProvider.future),
                  ]);
                } catch (_) {}
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  final scrollingDown =
                      ScrollAwareNavObserver.handleScrollNotification(
                        notification,
                      );
                  ref.read(bottomNavVisibleProvider.notifier).state =
                      !scrollingDown;
                  return false;
                },
                child: CustomScrollView(
                  physics: const ClampingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    // Headline, tiles and promo live in the SAME sliver
                    // as the top area: the hero image overflows its
                    // sliver (full-bleed natural aspect, feathered melt
                    // below the header), and a viewport paints an
                    // earlier sliver's overflow OVER later slivers --
                    // as separate slivers the melt washed the tiles
                    // out and hid the headline entirely (home body
                    // golden, PR #1835 UI HOLD). In one column they
                    // paint over the melt, as approved.
                    SliverToBoxAdapter(
                      child: Column(
                        children: [
                          const HomeTopArea(),
                          _HomeHeadline(l10n: l10n),
                          _CompactCategories(l10n: l10n),
                          const _PromoCarousel(),
                        ],
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _buildDiscoverySection(context, ref, l10n),
                    ),
                    // The floating nav is painted over the body, so the last card
                    // has to clear the nav's height plus whatever the device
                    // reserves at the bottom. A fixed height cannot: it is the same
                    // number on a phone with a home indicator and one without, and
                    // the harness renders at inset 0 so no golden can see the
                    // difference.
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height:
                            kCustomerNavClearance +
                            MediaQuery.paddingOf(context).bottom,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Eagerly loads the network images used by the Main Categories strip and
  /// the discovery cards so scrolling never shows an empty white placeholder.
  Widget _precacheSection(BuildContext context, WidgetRef ref) {
    ref.listen(activeCategoriesProvider, (_, next) {
      final categories = next.value;
      if (categories != null) {
        _precacheImageUrls(context, categories.map((c) => c.imageUrl ?? ''));
      }
    });
    ref.listen(discoveryEntriesProvider, (_, next) {
      final entries = next.value;
      if (entries == null) return;
      _precacheImageUrls(context, [
        for (final e in entries)
          if (e is MerchantDiscoveryEntry)
            e.merchant.imageUrl ?? ''
          else if (e is ProviderDiscoveryEntry)
            e.provider.profileImageUrl ?? '',
      ]);
    });
    return const SizedBox.shrink();
  }

  Widget _buildDiscoverySection(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 300),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Night-only light glass band behind the heading (UI
                // HOLD 7633529197): the dark melt behind it measured
                // RGB(133,111,209) in the golden, 3.80:1 under the
                // dayInk heading. The band lightens only that strip;
                // it is positioned, so no layout moves, and light
                // theme renders no band at all.
                if (dark)
                  Positioned(
                    left: -8,
                    right: -8,
                    top: -6,
                    bottom: -6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: HomeGlass.discoveryHeadingBand,
                        border: Border.all(color: HomeGlass.tabIdleMeltBorder),
                        borderRadius: BorderRadius.circular(
                          HomeGlass.discoveryHeadingBandRadius,
                        ),
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Icon(
                      Icons.local_fire_department_rounded,
                      // Over the light melt at night brandViolet is 1.85:1;
                      // the heading ink on its night band clears 4.5:1
                      // (UI HOLD 7630343532, 7633529197).
                      color: dark
                          ? HomeGlass.discoveryHeadingInk
                          : AppColors.brandViolet,
                      size: AppSpacing.d24,
                    ),
                    const SizedBox(width: AppSpacing.d8),
                    Flexible(
                      child: Text(
                        l10n.discoverBest,
                        style: AppTextStyles.titleLarge.copyWith(
                          // Dark ink in both themes: the melt behind the
                          // heading is light lavender at night too, where
                          // white measured 2.47:1 (UI HOLD 7630343532).
                          color: HomeGlass.discoveryHeadingInk,
                          fontWeight: FontWeight.w900,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _DiscoveryTabs(l10n: l10n),
          // Visual defect 3 (2026-12-16): the tabs-to-cards gap stack
          // (this 4 + the grid's 8 top padding) totals 12dp settled,
          // down from 16; the reveal offset below adds at most 12
          // more, transiently, instead of 26.
          const SizedBox(height: AppSpacing.d4),
          const _DiscoveryContent(),
        ],
      ),
    );
  }
}

/// Headline under the hero, from the Founder-approved image
/// (2026-12-11 16:58 EET): «دلوقتي .. كل اللي محتاجه» with the
/// «مطاعم • متاجر • خدمات .. وأكثر» line under it, centred over the
/// melting hero.
class _HomeHeadline extends StatelessWidget {
  const _HomeHeadline({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.d20,
        AppSpacing.d8,
        AppSpacing.d20,
        0,
      ),
      child: Column(
        children: [
          Text(
            l10n.homeHeadline,
            textAlign: TextAlign.center,
            style: AppTextStyles.headlineSmall.copyWith(
              color: HomeGlass.premiumCardText(dark),
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: AppSpacing.d4),
          Text(
            l10n.homeHeadlineSub,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium.copyWith(
              color: HomeGlass.premiumCardMuted(dark),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// The fixed landmark photo behind the whole home screen (glass-bg-v2):
/// the pyramids by day, Cairo Tower by night. The photo does not scroll;
/// the content scrolls over it. If the asset is missing, the theme
/// background shows instead of a broken image.
class _HomeBackground extends StatelessWidget {
  const _HomeBackground();

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Positioned.fill(
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Image.asset(
          HomeGlass.backgroundAsset(brightness),
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

sealed class _TileItem {
  const _TileItem();
}

class _CategoryTile extends _TileItem {
  const _CategoryTile(this.category);
  final PlatformCategory category;
}

class _ServiceTile extends _TileItem {
  const _ServiceTile(this.type, {this.iconUrl});
  final ServiceCategoryType type;
  final String? iconUrl;
}

class _CompactCategories extends ConsumerWidget {
  const _CompactCategories({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final servicesAsync = ref.watch(_homeServiceCategoriesProvider);
    final dbServices = servicesAsync.asData?.value ?? const <ServiceCategory>[];
    // A loaded list (even an empty one) is the admin's truth: disabled
    // service categories never reach the client (RLS only exposes
    // is_active rows), so absence from a loaded list means "not offered".
    // Only before the first load / on error do the fixed defaults stand in.
    final servicesLoaded = servicesAsync.asData != null;

    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 250),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          categoriesAsync.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => _shimmerStrip(context),
            error: (_, _) => _buildStrip(
              context,
              _mergeItems(
                const <PlatformCategory>[],
                dbServices,
                servicesLoaded: servicesLoaded,
              ),
            ),
            data: (categories) => _buildStrip(
              context,
              _mergeItems(
                categories,
                dbServices,
                servicesLoaded: servicesLoaded,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<_TileItem> _mergeItems(
    List<PlatformCategory> categories,
    List<ServiceCategory> dbServices, {
    required bool servicesLoaded,
  }) {
    final sortedCategories = [...categories]..sort(compareHomeCategories);

    // Once loaded, the service_categories table decides what is offered:
    // a type missing from it (disabled in admin, so RLS hides the row, or
    // never seeded) must not reappear through the fixed priority defaults
    // or through a platform category tile that represents it.
    final activeServiceTypes = <ServiceCategoryType>{
      for (final s in dbServices)
        if (s.isActive) s.type,
    };

    final representedServices = <ServiceCategoryType>{};
    final items = <_TileItem>[];

    for (final c in sortedCategories) {
      final combined = '${c.name} ${c.nameAr ?? ''} ${c.nameEn ?? ''}';
      final sType = categoryNameToServiceType(combined);
      if (servicesLoaded &&
          sType != null &&
          !activeServiceTypes.contains(sType)) {
        continue;
      }
      if (sType != null) {
        representedServices.add(sType);
      }
      items.add(_CategoryTile(c));
    }

    final serviceIcons = <ServiceCategoryType, String?>{
      for (final s in dbServices)
        if (s.isActive && s.iconUrl != null && s.iconUrl!.trim().isNotEmpty)
          s.type: s.iconUrl,
    };

    for (final s in dbServices) {
      if (!s.isActive || s.type == ServiceCategoryType.other) continue;
      if (representedServices.add(s.type)) {
        items.add(_ServiceTile(s.type, iconUrl: s.iconUrl));
      }
    }

    if (!servicesLoaded) {
      for (final sType in serviceCategoryPriority) {
        if (representedServices.add(sType)) {
          items.add(_ServiceTile(sType, iconUrl: serviceIcons[sType]));
        }
      }
    }

    if (items.isNotEmpty) return items;
    // Loaded and empty (e.g. every service category disabled in admin):
    // an honest empty strip, never the fixed defaults.
    return servicesLoaded ? const <_TileItem>[] : _allDefaultServiceItems;
  }

  Widget _shimmerStrip(BuildContext context) {
    return SizedBox(
      height: _scaledStripHeight(context, _stripHeight),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
        itemCount: 8,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, _) => SizedBox(
          width: _scaledTileWidth(context),
          child: const ShimmerCard(),
        ),
      ),
    );
  }

  Widget _buildStrip(BuildContext context, List<_TileItem> items) {
    if (items.isEmpty) {
      return Padding(
        key: const ValueKey('home_categories_empty'),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
        child: Text(l10n.noResults, style: AppTextStyles.bodyMedium),
      );
    }
    return SizedBox(
      height: _scaledStripHeight(context, _stripHeight),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) => _buildTile(context, items[index]),
      ),
    );
  }

  Widget _buildTile(BuildContext context, _TileItem item) => switch (item) {
    _CategoryTile(:final category) => _buildCategoryTile(context, category),
    _ServiceTile(:final type, :final iconUrl) => _buildServiceTile(
      context,
      type,
      iconUrl: iconUrl,
    ),
  };

  Widget _buildCategoryTile(BuildContext context, PlatformCategory category) {
    final combinedName =
        '${category.name} ${category.nameAr ?? ''} ${category.nameEn ?? ''}';
    final serviceType = categoryNameToServiceType(combinedName);
    final merchantType = categoryNameToMerchantType(combinedName);

    final icon = serviceType != null
        ? serviceCategoryIcon(serviceType)
        : merchantCategoryIcon(combinedName);
    final fallbackUrl = serviceType != null
        ? defaultServiceImageUrl(serviceType)
        : defaultCategoryImageUrl(combinedName);

    return PressableScale(
      onTap: () {
        if (serviceType != null) {
          context.push('/home-services/providers/${serviceType.name}');
        } else if (merchantType?.name == 'home' ||
            combinedName.toLowerCase().contains('home service')) {
          context.push('/home-services');
        } else {
          final typeParam = merchantType?.name ?? 'other';
          context.push('/market?type=$typeParam');
        }
      },
      child: _tileCard(
        context,
        label: category.displayName(
          Directionality.of(context) == TextDirection.rtl,
        ),
        // The admin-configured category image (owner-only upload in
        // the admin panel) wins; the bundled asset, then the fallback
        // image, then the icon show when none is configured.
        icon: Category3dTileIcon(
          color: AppColors.brandPurple,
          icon: icon,
          size: 56,
          networkImageUrl: category.imageUrl,
          assetImagePath: merchantCategoryAsset(combinedName),
          fallbackImageUrl: fallbackUrl,
        ),
      ),
    );
  }

  Widget _buildServiceTile(
    BuildContext context,
    ServiceCategoryType type, {
    String? iconUrl,
  }) {
    final icon = serviceCategoryIcon(type);
    final label = serviceTypeLabel(type, AppLocalizations.of(context));

    return PressableScale(
      onTap: () => context.push('/home-services/providers/${type.name}'),
      child: _tileCard(
        context,
        label: label,
        icon: Category3dTileIcon(
          color: AppColors.brandPurple,
          icon: icon,
          size: 56,
          networkImageUrl: iconUrl,
          fallbackImageUrl: defaultServiceImageUrl(type),
        ),
      ),
    );
  }

  /// One service/category button as a glass card group: the icon (or
  /// the admin-configured image) on top and its label UNDER it inside
  /// the same card (Founder direction 2026-12-11 17:01 EET, approved
  /// image category tiles).
  Widget _tileCard(
    BuildContext context, {
    required String label,
    required Widget icon,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: _scaledTileWidth(context),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.d4,
          AppSpacing.d8,
          AppSpacing.d4,
          AppSpacing.d4,
        ),
        decoration: BoxDecoration(
          color: HomeGlass.chipTint(dark),
          borderRadius: AppSpacing.borderRadiusXl,
          border: Border.all(color: HomeGlass.chipBorder(dark)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(height: AppSpacing.d4),
            SizedBox(
              height: _scaledStripHeight(context, _tileLabelHeight),
              child: Center(
                child: Text(
                  label,
                  style: AppTextStyles.labelSmall.copyWith(
                    fontWeight: FontWeight.w700,
                    color: HomeGlass.chipText(dark),
                  ),
                  textAlign: TextAlign.center,
                  textScaler: _stripLabelScaler(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayfulServiceCardReveal extends StatelessWidget {
  const _PlayfulServiceCardReveal({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final delayMs = (index * 65).clamp(0, 520);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 460 + delayMs),
      curve: Curves.easeOutBack,
      builder: (context, value, animatedChild) {
        final safeOpacity = value.clamp(0.0, 1.0);
        // 12dp entry offset (visual defect 3): the old 26dp read as
        // dead space under the tabs while cards were still rising.
        final slideY = (1.0 - value) * 12.0;
        final scale = 0.90 + (0.10 * value);
        return Opacity(
          opacity: safeOpacity,
          child: Transform.translate(
            offset: Offset(0, slideY),
            child: Transform.scale(scale: scale, child: animatedChild),
          ),
        );
      },
      child: child,
    );
  }
}

class _DiscoveryTabs extends ConsumerWidget {
  const _DiscoveryTabs({required this.l10n});

  final AppLocalizations l10n;

  static const _modes = [
    DiscoveryMode.recommended,
    DiscoveryMode.popular,
    DiscoveryMode.favorites,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(discoveryModeProvider);
    final selected = _modes.indexOf(mode);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: PremiumDiscoveryTabs(
        labels: [l10n.topRated, l10n.mostRequested, l10n.favorites],
        icons: const [
          Icons.star_rounded,
          Icons.local_fire_department_rounded,
          Icons.favorite_rounded,
        ],
        selectedIndex: selected < 0 ? 0 : selected,
        onSelected: (index) =>
            ref.read(discoveryModeProvider.notifier).state = _modes[index],
        // Home tabs sit over the light hero melt; dark idle tabs need
        // the melt surface + dark ink (UI HOLD 7630343532).
        overLightMelt: true,
      ),
    );
  }
}

class _DiscoveryContent extends ConsumerWidget {
  const _DiscoveryContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entriesAsync = ref.watch(discoveryEntriesProvider);
    final mode = ref.watch(discoveryModeProvider);
    final placement = ref.watch(discoveryPlacementProvider).asData?.value;
    final l10n = AppLocalizations.of(context);
    String? distanceOf(DiscoveryEntry e) {
      final km = placement?.distanceKm[discoveryKey(e)];
      if (km == null) return null;
      final d = formatDistance(km);
      return d.meters
          ? l10n.homeDistanceMeters(d.value)
          : l10n.homeDistanceKm(d.value);
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.03, 0),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: entriesAsync.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => Column(
          key: const ValueKey('shimmer'),
          children: [
            for (var i = 0; i < 5; i++)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: ShimmerCard(height: 96),
              ),
          ],
        ),
        // A failed read is not an empty result: "no results" with no way to
        // ask again left the customer unable to tell a slow connection from a
        // broken one, and the store list is the whole point of this screen
        // (19 Dec founder report).
        error: (error, _) => Padding(
          key: const ValueKey('error'),
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            art: GenieKind.error,
            message: appErrorMessage(l10n, error),
            onRetry: () {
              ref.invalidate(discoveryBaseEntriesProvider);
              ref.invalidate(discoveryEntriesProvider);
            },
            retryLabel: l10n.retry,
          ),
        ),
        data: (entries) {
          if (entries.isEmpty) {
            return Padding(
              key: const ValueKey('empty'),
              padding: const EdgeInsets.all(20),
              child: mode == DiscoveryMode.favorites
                  ? PremiumEmptyState(
                      art: GenieKind.emptyFavorites,
                      icon: Icons.favorite_border_rounded,
                      title: AppLocalizations.of(context).noFavorites,
                      message: AppLocalizations.of(context).noFavoritesMessage,
                    )
                  : PremiumEmptyState(
                      art: GenieKind.trackSearching,
                      icon: Icons.store_outlined,
                      title: AppLocalizations.of(context).noResults,
                      message: AppLocalizations.of(context).nearbyEmptyHint,
                    ),
            );
          }
          return Column(
            key: ValueKey('entries_${mode.name}_${entries.length}'),
            children: [
              if (mode == DiscoveryMode.nearby && (placement?.widened ?? false))
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      l10n.homeNearbyWidened,
                      key: const ValueKey('home-nearby-widened'),
                      style: AppTextStyles.labelMedium.copyWith(
                        color: context.colorScheme.onSurfaceVariant,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ),
              _entriesLayout(context, mode, entries, distanceOf),
            ],
          );
        },
      ),
    );
  }

  /// Approved image: two premium cards side by side on a phone.
  /// Narrow screens and large text fall back to one horizontal card
  /// per row so names and the delivery bar never squeeze.
  Widget _entriesLayout(
    BuildContext context,
    DiscoveryMode mode,
    List<DiscoveryEntry> entries,
    String? Function(DiscoveryEntry) distanceOf,
  ) {
    final width = MediaQuery.sizeOf(context).width;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final twoColumn = width >= 340 && scale <= 1.3;
    if (!twoColumn) {
      return Column(
        children: [
          for (var i = 0; i < entries.length; i++)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, AppSpacing.d8, 20, 0),
              child: _PlayfulServiceCardReveal(
                key: ValueKey('card_${mode.name}_$i'),
                index: i,
                child: _buildEntryCard(
                  context,
                  entries[i],
                  distanceOf(entries[i]),
                ),
              ),
            ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, AppSpacing.d8, 20, 0),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 252 * scale.clamp(1.0, 1.3),
        ),
        itemCount: entries.length,
        itemBuilder: (context, i) => _PlayfulServiceCardReveal(
          key: ValueKey('card_${mode.name}_$i'),
          index: i,
          child: _buildEntryCard(
            context,
            entries[i],
            distanceOf(entries[i]),
            vertical: true,
          ),
        ),
      ),
    );
  }

  Widget _buildEntryCard(
    BuildContext context,
    DiscoveryEntry entry,
    String? distance, {
    bool vertical = false,
  }) {
    final l10n = AppLocalizations.of(context);
    if (entry is MerchantDiscoveryEntry) {
      final merchant = entry.merchant;
      return PremiumMerchantCard(
        vertical: vertical,
        imageUrl: merchant.imageUrl,
        emoji: merchantEmoji(merchant.type),
        color: merchantTypeColor(merchant.type),
        name: merchant.name,
        typeLabel: merchantTypeLabel(merchant.type, l10n),
        open: merchant.isOpenNow,
        openLabel: merchant.isOpenNow ? l10n.open : l10n.closed,
        rating: merchant.rating,
        ratingCount: merchant.ratingCount,
        // Ribbon only from real fields: featured, else verified.
        // The merchant data carries no discount, so none is shown.
        ribbonLabel: merchant.isFeatured
            ? l10n.featured
            : merchant.isVerified
            ? l10n.verified
            : null,
        deliveryLabel: merchant.deliveryAvailable
            ? _deliveryTimeLabel(l10n)
            : null,
        feeLabel: merchant.deliveryAvailable
            ? (merchant.deliveryFee ?? 0) > 0
                  ? '${formatMoney(merchant.deliveryFee)} '
                        '${l10n.currencySymbol}'
                  : l10n.freeDelivery
            : null,
        metaLabel: distance,
        favoriteId: merchant.id,
        onTap: () => context.push('/market/merchant/${merchant.id}'),
      );
    }
    if (entry is NearbyShopDiscoveryEntry) {
      final shop = entry.shop;
      return PremiumMerchantCard(
        vertical: vertical,
        imageUrl: shop.logoUrl ?? shop.coverUrl,
        emoji: merchantEmoji(shop.type),
        color: merchantTypeColor(shop.type),
        name: shop.name,
        typeLabel:
            _categoriesLine(l10n, shop.categories) ??
            merchantTypeLabel(shop.type, l10n),
        open: shop.isOpen,
        openLabel: shop.isOpen ? l10n.open : l10n.closed,
        rating: shop.rating,
        ratingCount: shop.totalReviews,
        metaLabel: distance,
        // No favorite heart: favorites are auth-only and a guest sees
        // this list too.
        onTap: () => context.push('/market/merchant/${shop.id}'),
      );
    }
    if (entry is ProviderDiscoveryEntry) {
      final provider = entry.provider;
      return PremiumMerchantCard(
        vertical: vertical,
        imageUrl: provider.profileImageUrl,
        emoji: serviceTypeEmoji(provider.categoryType),
        color: serviceTypeColor(provider.categoryType),
        name: provider.name,
        typeLabel: serviceTypeLabel(provider.categoryType, l10n),
        open: provider.isAvailable,
        openLabel: provider.isAvailable ? l10n.available : l10n.unavailable,
        rating: provider.rating,
        ratingCount: provider.ratingCount,
        ribbonLabel: provider.isVerified ? l10n.verified : null,
        feeLabel: provider.hourlyRate != null
            ? '${formatMoney(provider.hourlyRate)} '
                  '${l10n.currencySymbol}${l10n.perHour}'
            : null,
        metaLabel: distance,
        onTap: () => context.push(
          '/home-services/category/${provider.categoryType.name}',
          extra: provider,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// "restaurants · sweets · grocery +2": at most three category names from the
/// server (already in the user's language), then how many are left.
String? _categoriesLine(AppLocalizations l10n, List<String> categories) {
  if (categories.isEmpty) return null;
  final shown = categories.take(3).toList();
  final rest = categories.length - shown.length;
  final names = shown.join(' · ');
  return rest > 0 ? '$names ${l10n.homeMoreCategories(rest)}' : names;
}

/// One delivery time everywhere on home: 30-40 minutes (owner rule).
/// Western numerals only; the unit comes from l10n.
String _deliveryTimeLabel(AppLocalizations l10n) =>
    '30-40 ${l10n.minutesShort}';

class _PromoCarousel extends ConsumerStatefulWidget {
  const _PromoCarousel();

  @override
  ConsumerState<_PromoCarousel> createState() => _PromoCarouselState();
}

class _PromoCarouselState extends ConsumerState<_PromoCarousel> {
  late final PageController _controller;
  Timer? _timer;
  int _current = 0;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController(viewportFraction: 0.92);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _syncAutoPlay(int count) {
    if (count == _count) return;
    _count = count;
    _timer?.cancel();
    _timer = null;
    if (_current >= count) _current = 0;
    if (count <= 1) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_controller.hasClients) return;
      final next = (_current + 1) % count;
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  Future<void> _handleTap(BuildContext context, Campaign campaign) async {
    final l10n = AppLocalizations.of(context);
    final cta = campaign.cta;
    if (cta != null) {
      switch (cta.type) {
        case CampaignCtaType.copyCode:
          final code = cta.code;
          if (code == null) return;
          await Clipboard.setData(ClipboardData(text: code));
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(
              content: Text(l10n.codeCopied),
              duration: const Duration(milliseconds: 1500),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          );
          return;
        case CampaignCtaType.externalUrl:
          final url = cta.url;
          if (url != null) {
            await launchUrl(
              Uri.parse(url),
              mode: LaunchMode.externalApplication,
            );
          }
          return;
        case CampaignCtaType.internalRoute:
          final route = cta.route;
          if (route != null &&
              NotificationChannels.isAllowed(
                route,
                context: AppContext.customer,
              )) {
            unawaited(context.push(route));
          }
          return;
        case CampaignCtaType.entity:
        case CampaignCtaType.none:
          break;
      }
    }
    if (context.mounted) {
      unawaited(context.push('/campaign/${campaign.id}'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final campaignsAsync = ref.watch(activeCampaignsProvider);

    return campaignsAsync.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => const _PromoCarouselLoading(),
      error: (_, _) => const SizedBox.shrink(),
      data: (campaigns) {
        if (campaigns.isEmpty) return const SizedBox.shrink();
        final count = campaigns.length;
        _syncAutoPlay(count);
        return AnimatedFadeIn(
          delay: const Duration(milliseconds: 450),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Column(
              children: [
                SizedBox(
                  height: 205,
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: count,
                    onPageChanged: (i) => setState(() => _current = i),
                    itemBuilder: (context, index) {
                      final campaign = campaigns[index];
                      return GestureDetector(
                        onTap: () => _handleTap(context, campaign),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _PromoSlide(campaign: campaign),
                        ),
                      );
                    },
                  ),
                ),
                if (count > 1) ...[
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < count; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: _current == i ? 22 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: _current == i
                                ? AppColors.brandPurple
                                : context.colorScheme.outlineVariant.withValues(
                                    alpha: 0.5,
                                  ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PromoCarouselLoading extends StatelessWidget {
  const _PromoCarouselLoading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: ShimmerBox(width: double.infinity, height: 205, borderRadius: 24),
    );
  }
}

List<Color> _campaignColors(Campaign campaign) {
  switch (campaign.priority) {
    case CampaignPriority.critical:
      return const [Color(0xFF991B1B), Color(0xFFF87171)];
    case CampaignPriority.important:
      return const [Color(0xFF92400E), Color(0xFFFBBF24)];
    case CampaignPriority.normal:
      switch (campaign.campaignType) {
        case CampaignType.coupon:
          return const [Color(0xFF0D9488), Color(0xFF14B8A6)];
        case CampaignType.offer:
        case CampaignType.promotion:
        case CampaignType.productPromotion:
        case CampaignType.servicePromotion:
          return const [AppColors.brandPurpleDeep, AppColors.brandViolet];
        case CampaignType.outage:
        case CampaignType.importantNotice:
        case CampaignType.emergencyNotice:
        case CampaignType.safetyNotice:
          return const [Color(0xFFBE185D), Color(0xFFF43F5E)];
        case CampaignType.announcement:
        case CampaignType.informational:
        case CampaignType.serviceAnnouncement:
          return const [Color(0xFF1E40AF), Color(0xFF3B82F6)];
      }
  }
}

class _PromoSlide extends ConsumerWidget {
  const _PromoSlide({required this.campaign});

  final Campaign campaign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final name = (!isRtl && campaign.nameEn?.isNotEmpty == true)
        ? campaign.nameEn!
        : (campaign.nameAr.isNotEmpty
              ? campaign.nameAr
              : (campaign.nameEn ?? campaign.nameAr));
    final subtitle = (!isRtl && campaign.subtitleEn?.isNotEmpty == true)
        ? campaign.subtitleEn
        : (campaign.subtitleAr?.isNotEmpty == true
              ? campaign.subtitleAr
              : campaign.subtitleEn);
    final colors = _campaignColors(campaign);
    final coupon = campaign.cta?.type == CampaignCtaType.copyCode
        ? campaign.cta?.code
        : null;
    final imageUrl = ref
        .watch(campaignMediaUrlProvider(campaign.imagePath))
        .value;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: colors,
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.34),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (imageUrl != null)
            Image.network(
              imageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [
                  colors.first.withValues(alpha: 0.72),
                  colors.last.withValues(alpha: 0.86),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: context.textTheme.headlineSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (coupon != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          l10n.copyCode,
                          style: AppTextStyles.labelMedium.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (coupon != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      coupon,
                      style: AppTextStyles.labelMedium.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget merchantHeaderGradient(BuildContext context, Color color, String emoji) {
  return DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: [color.withValues(alpha: 0.55), color.withValues(alpha: 0.15)],
      ),
    ),
    child: Center(
      child: Text(
        emoji,
        style: AppTextStyles.displaySmall.copyWith(fontSize: 44),
      ),
    ),
  );
}
