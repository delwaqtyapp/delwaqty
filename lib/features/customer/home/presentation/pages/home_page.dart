import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/favorite_button.dart';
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
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/shared/widgets/scroll_aware_nav.dart';
import 'package:delwaqty/data/repositories/cached_service_booking_repository.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/app_elevation.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/quick_rating_gate.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_approval_popup.dart';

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
          if (!isGuest) const WorkApprovalPopupGate(),
          if (!isGuest) const QuickRatingGate(),
          _precacheSection(context, ref),
          Scaffold(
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
                    SliverToBoxAdapter(
                      child: Column(
                        children: [
                          const HomeTopArea(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                            child: _DirectOrderButton(
                              l10n: l10n,
                              onTap: () => context.push('/direct-delivery'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SliverToBoxAdapter(child: _CompactCategories(l10n: l10n)),
                    const SliverToBoxAdapter(child: _PromoCarousel()),
                    SliverToBoxAdapter(
                      child: _buildDiscoverySection(context, ref, l10n),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 120)),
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
    return AnimatedFadeIn(
      delay: const Duration(milliseconds: 300),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 14),
          _DiscoveryTabs(l10n: l10n),
          const SizedBox(height: 6),
          const _DiscoveryContent(),
        ],
      ),
    );
  }
}

class _DirectOrderButton extends StatefulWidget {
  const _DirectOrderButton({required this.l10n, required this.onTap});

  final AppLocalizations l10n;
  final VoidCallback onTap;

  @override
  State<_DirectOrderButton> createState() => _DirectOrderButtonState();
}

class _DirectOrderButtonState extends State<_DirectOrderButton>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Container(
          // Height grows with the text scale: the two-line Arabic
          // title/subtitle must not clip at large text scales. A fixed
          // (scaled) height is required because the CTA sits in an
          // unbounded-height slot in the hero stack.
          height:
              84 *
              MediaQuery.textScalerOf(context)
                  .scale(1.0)
                  .clamp(1.0, 1.8)
                  .toDouble(),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [
                Color(0xFF1E1B4B),
                AppColors.brandPurple,
                AppColors.brandViolet,
                Color(0xFF0EA5E9),
              ],
              stops: [0.0, 0.35, 0.72, 1.0],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.32),
              width: 1.2,
            ),
            boxShadow: [
              ...AppElevation.shadowGlow,
              BoxShadow(
                color: AppColors.brandPurple.withValues(alpha: 0.30),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              final pulse = (math.sin(t * math.pi * 2) + 1) * 0.5;
              final floatY = math.sin(t * math.pi * 2) * 2.0;
              final arrowNudge =
                  (isRtl ? -1 : 1) * math.sin(t * math.pi * 2) * 2.0;

              return Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final shiftX = (t * 2.6 - 0.8) * constraints.maxWidth;
                        return Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Transform.translate(
                            offset: Offset(shiftX, 0),
                            child: FractionallySizedBox(
                              widthFactor: 0.42,
                              heightFactor: 1.6,
                              child: Transform.rotate(
                                angle: -0.35,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.white.withValues(alpha: 0.0),
                                        Colors.white.withValues(alpha: 0.16),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 52,
                          height: 52,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Transform.scale(
                                scale: 0.90 + 0.16 * pulse,
                                child: Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.42 * (1 - pulse),
                                      ),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: AlignmentDirectional.topStart,
                                    end: AlignmentDirectional.bottomEnd,
                                    colors: [
                                      Colors.white.withValues(alpha: 0.30),
                                      Colors.white.withValues(alpha: 0.12),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.38),
                                  ),
                                ),
                                child: Transform.translate(
                                  offset: Offset(0, floatY),
                                  child: const Icon(
                                    Icons.two_wheeler_rounded,
                                    size: 24,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 2,
                                right: 2,
                                child: Container(
                                  width: 16,
                                  height: 16,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF1E1B4B),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.bolt_rounded,
                                    size: 12,
                                    color: AppColors.brandGold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.l10n.orderDirectly,
                                style: AppTextStyles.bodyLarge.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15.5,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                widget.l10n.orderNowFast,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            color: Colors.white.withValues(alpha: 0.22),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.36),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.14),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Transform.translate(
                            offset: Offset(arrowNudge, 0),
                            child: Icon(
                              isRtl
                                  ? Icons.arrow_back_rounded
                                  : Icons.arrow_forward_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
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
              _mergeItems(const <PlatformCategory>[], dbServices),
            ),
            data: (categories) =>
                _buildStrip(context, _mergeItems(categories, dbServices)),
          ),
        ],
      ),
    );
  }

  List<_TileItem> _mergeItems(
    List<PlatformCategory> categories,
    List<ServiceCategory> dbServices,
  ) {
    final sortedCategories = [...categories]
      ..sort(
        (a, b) => categoryRank('${a.name} ${a.nameAr ?? ''} ${a.nameEn ?? ''}')
            .compareTo(
              categoryRank('${b.name} ${b.nameAr ?? ''} ${b.nameEn ?? ''}'),
            ),
      );

    final representedServices = <ServiceCategoryType>{};
    final items = <_TileItem>[];

    for (final c in sortedCategories) {
      final combined = '${c.name} ${c.nameAr ?? ''} ${c.nameEn ?? ''}';
      final sType = categoryNameToServiceType(combined);
      if (sType != null) {
        representedServices.add(sType);
      }
      items.add(_CategoryTile(c));
    }

    final serviceIcons = <ServiceCategoryType, String?>{
      for (final s in dbServices)
        if (s.iconUrl != null && s.iconUrl!.trim().isNotEmpty)
          s.type: s.iconUrl,
    };

    for (final s in dbServices) {
      if (s.type == ServiceCategoryType.other) continue;
      if (representedServices.add(s.type)) {
        items.add(_ServiceTile(s.type, iconUrl: s.iconUrl));
      }
    }

    for (final sType in serviceCategoryPriority) {
      if (representedServices.add(sType)) {
        items.add(_ServiceTile(sType, iconUrl: serviceIcons[sType]));
      }
    }

    return items.isEmpty ? _allDefaultServiceItems : items;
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
        itemBuilder: (_, _) => const SizedBox(width: 74, child: ShimmerCard()),
      ),
    );
  }

  Widget _buildStrip(BuildContext context, List<_TileItem> items) {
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
      child: SizedBox(
        width: 74,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Category3dTileIcon(
              color: AppColors.brandPurple,
              icon: icon,
              networkImageUrl: category.imageUrl,
              assetImagePath: merchantCategoryAsset(combinedName),
              fallbackImageUrl: fallbackUrl,
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: _scaledStripHeight(context, _tileLabelHeight),
              child: Center(
                child: Text(
                  category.displayName(
                    Directionality.of(context) == TextDirection.rtl,
                  ),
                  style: AppTextStyles.labelSmall.copyWith(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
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

  Widget _buildServiceTile(
    BuildContext context,
    ServiceCategoryType type, {
    String? iconUrl,
  }) {
    final icon = serviceCategoryIcon(type);
    final label = serviceTypeLabel(type, AppLocalizations.of(context));

    return PressableScale(
      onTap: () => context.push('/home-services/providers/${type.name}'),
      child: SizedBox(
        width: 74,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Category3dTileIcon(
              color: AppColors.brandPurple,
              icon: icon,
              networkImageUrl: iconUrl,
              fallbackImageUrl: defaultServiceImageUrl(type),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: _scaledStripHeight(context, _tileLabelHeight),
              child: Center(
                child: Text(
                  label,
                  style: AppTextStyles.labelSmall.copyWith(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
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
        final slideY = (1.0 - value) * 26.0;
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

class _DiscoveryTabs extends ConsumerStatefulWidget {
  const _DiscoveryTabs({required this.l10n});

  final AppLocalizations l10n;

  @override
  ConsumerState<_DiscoveryTabs> createState() => _DiscoveryTabsState();
}

class _DiscoveryTabsState extends ConsumerState<_DiscoveryTabs> {
  int _selectedIndex = 0;

  static const _modes = [
    DiscoveryMode.nearby,
    DiscoveryMode.recommended,
    DiscoveryMode.popular,
    DiscoveryMode.favorites,
  ];

  List<String> get _labels => [
    widget.l10n.closest,
    widget.l10n.topRated,
    widget.l10n.mostRequested,
    widget.l10n.favorites,
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        // Height grows with the text scale so the Arabic tab labels
        // never chop inside the pill.
        height:
            44 *
            MediaQuery.textScalerOf(context)
                .scale(1.0)
                .clamp(1.0, 1.8)
                .toDouble(),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.25)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: _labels.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final selected = _selectedIndex == index;
            return PressableScale(
              onTap: () {
                if (_selectedIndex == index) return;
                setState(() => _selectedIndex = index);
                ref.read(discoveryModeProvider.notifier).state = _modes[index];
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  gradient: selected
                      ? const LinearGradient(
                          colors: [
                            AppColors.brandPurpleDeep,
                            AppColors.brandViolet,
                          ],
                        )
                      : null,
                  color: selected ? null : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: AppColors.brandPurple.withValues(
                              alpha: 0.28,
                            ),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: Text(
                    _labels[index],
                    style: AppTextStyles.labelLarge.copyWith(
                      color: selected ? Colors.white : cs.onSurfaceVariant,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                  ),
                ),
              ),
            );
          },
        ),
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
        error: (_, _) => Padding(
          key: const ValueKey('error'),
          padding: const EdgeInsets.all(20),
          child: PremiumEmptyState(
            art: GenieKind.trackSearching,
            icon: Icons.store_outlined,
            title: AppLocalizations.of(context).noResults,
            message: AppLocalizations.of(context).errorLoading,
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
              for (var i = 0; i < entries.length; i++)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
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
        },
      ),
    );
  }

  Widget _buildEntryCard(
    BuildContext context,
    DiscoveryEntry entry,
    String? distance,
  ) {
    if (entry is MerchantDiscoveryEntry) {
      final merchant = entry.merchant;
      return _HomeDiscoveryListCard(
        imageUrl: merchant.imageUrl,
        emoji: merchantEmoji(merchant.type),
        color: merchantTypeColor(merchant.type),
        name: merchant.name,
        typeLabel: merchantTypeLabel(
          merchant.type,
          AppLocalizations.of(context),
        ),
        open: merchant.isOpenNow,
        openLabel: merchant.isOpenNow
            ? AppLocalizations.of(context).open
            : AppLocalizations.of(context).closed,
        rating: merchant.rating,
        ratingCount: merchant.ratingCount,
        subtitle: _joinSubtitle(
          distance,
          merchant.deliveryAvailable && (merchant.deliveryFee ?? 0) > 0
              ? '${(merchant.deliveryFee ?? 0).toStringAsFixed(0)} ${AppLocalizations.of(context).currencySymbol}'
              : merchant.deliveryAvailable
              ? AppLocalizations.of(context).freeDelivery
              : merchant.estimatedDeliveryMinutes != null
              ? '${merchant.estimatedDeliveryMinutes} ${AppLocalizations.of(context).minutesShort}'
              : null,
        ),
        favoriteId: merchant.id,
        onTap: () => context.push('/market/merchant/${merchant.id}'),
      );
    }
    if (entry is ProviderDiscoveryEntry) {
      final provider = entry.provider;
      return _HomeDiscoveryListCard(
        imageUrl: provider.profileImageUrl,
        emoji: serviceTypeEmoji(provider.categoryType),
        color: serviceTypeColor(provider.categoryType),
        name: provider.name,
        typeLabel: serviceTypeLabel(
          provider.categoryType,
          AppLocalizations.of(context),
        ),
        open: provider.isAvailable,
        openLabel: provider.isAvailable
            ? AppLocalizations.of(context).available
            : AppLocalizations.of(context).unavailable,
        rating: provider.rating,
        ratingCount: provider.ratingCount,
        subtitle: _joinSubtitle(
          distance,
          provider.hourlyRate != null
              ? '${provider.hourlyRate!.toStringAsFixed(0)} ${AppLocalizations.of(context).currencySymbol}${AppLocalizations.of(context).perHour}'
              : null,
        ),
        onTap: () => context.push(
          '/home-services/category/${provider.categoryType.name}',
          extra: provider,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// "4.2 km · 15 EGP": the distance first, then the price or time line.
String? _joinSubtitle(String? distance, String? rest) {
  if (distance == null) return rest;
  if (rest == null) return distance;
  return '$distance \u2022 $rest';
}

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

class _HomeDiscoveryListCard extends StatelessWidget {
  const _HomeDiscoveryListCard({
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
    this.subtitle,
    this.favoriteId,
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
  final String? subtitle;
  final String? favoriteId;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      onTap: onTap,
      radius: 22,
      color: context.colorScheme.surfaceContainerLowest,
      borderColor: context.colorScheme.outlineVariant.withValues(alpha: 0.15),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 108,
              height: 108,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: color.withValues(alpha: 0.18)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(17),
                child: imageUrl != null
                    ? Image.network(
                        imageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            merchantHeaderGradient(context, color, emoji),
                      )
                    : merchantHeaderGradient(context, color, emoji),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isolateLtr(name),
                          style: context.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _StatusBadge(open: open, label: openLabel),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          typeLabel,
                          style: AppTextStyles.labelSmall.copyWith(
                            fontSize: 10,
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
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
                              rating.toStringAsFixed(1),
                              style: context.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                              ),
                            ),
                            if (ratingCount > 0) ...[
                              const SizedBox(width: 2),
                              Text(
                                '($ratingCount)',
                                style: context.textTheme.bodySmall?.copyWith(
                                  color: context.colorScheme.onSurfaceVariant,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Spacer(),
                      if (favoriteId != null)
                        FavoriteButton(
                          targetId: favoriteId!,
                          type: FavoriteType.merchant,
                          size: 18,
                        ),
                    ],
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        const Icon(
                          Icons.delivery_dining_rounded,
                          size: 14,
                          color: AppColors.brandPurple,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            subtitle!,
                            style: context.textTheme.bodySmall?.copyWith(
                              color: AppColors.brandPurple,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.open, required this.label});

  final bool open;
  final String label;

  @override
  Widget build(BuildContext context) {
    final dotColor = open ? AppColors.successLight : AppColors.errorLight;
    final bg = dotColor.withValues(alpha: 0.14);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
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
