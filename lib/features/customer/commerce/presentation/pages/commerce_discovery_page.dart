import 'package:flutter/material.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/shared/widgets/inline_retry_notice.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_card.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/premium_merchant_card.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_type_chip.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_badge.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/pressable_scale.dart';
import 'package:delwaqty/shared/widgets/responsive_content.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/utils/money_format.dart';

final _merchantsFutureProvider = FutureProvider<List<Merchant>>((ref) async {
  final repo = ref.watch(merchantRepositoryProvider);
  return repo.getMerchants();
});

final _featuredFutureProvider = FutureProvider<List<Merchant>>((ref) async {
  final repo = ref.watch(merchantRepositoryProvider);
  return repo.getFeaturedMerchants();
});

final _selectedTypeProvider = StateProvider.autoDispose<MerchantType?>(
  (_) => null,
);

class CommerceDiscoveryPage extends ConsumerStatefulWidget {
  const CommerceDiscoveryPage({super.key});

  @override
  ConsumerState<CommerceDiscoveryPage> createState() =>
      _CommerceDiscoveryPageState();
}

class _CommerceDiscoveryPageState extends ConsumerState<CommerceDiscoveryPage> {
  String? _lastQueryType;
  final _searchController = TextEditingController();
  String _searchQuery = '';
  bool _openNowOnly = false;

  /// Approved-image tabs (2026-12-11): 0 الأعلى تقييماً,
  /// 1 الأكثر طلباً, 2 المفضلة. They sort/filter the main list.
  int _sortTab = 0;
  Set<String>? _favoriteIds;
  bool _favoritesLoading = false;

  Future<void> _selectSortTab(int index) async {
    setState(() => _sortTab = index);
    if (index != 2) return;
    setState(() => _favoritesLoading = true);
    try {
      final favorites = await ref
          .read(favoriteRepositoryProvider)
          .getFavorites(type: FavoriteType.merchant);
      if (!mounted) return;
      setState(() {
        _favoriteIds = {for (final f in favorites) f.targetId};
        _favoritesLoading = false;
      });
    } catch (_) {
      // Guests have no favorites: the tab shows the empty state.
      if (!mounted) return;
      setState(() {
        _favoriteIds = const {};
        _favoritesLoading = false;
      });
    }
  }

  List<Merchant> _sortedForTab(List<Merchant> merchants) {
    final list = [...merchants];
    switch (_sortTab) {
      case 1:
        list.sort((a, b) => b.ratingCount.compareTo(a.ratingCount));
        return list;
      case 2:
        final ids = _favoriteIds ?? const <String>{};
        return list.where((m) => ids.contains(m.id)).toList();
      default:
        list.sort((a, b) => b.rating.compareTo(a.rating));
        return list;
    }
  }

  static const List<Set<MerchantType>> _typeFamilies = [
    {
      MerchantType.grocery,
      MerchantType.supermarket,
      MerchantType.vegetables,
      MerchantType.fruits,
      MerchantType.dairy,
      MerchantType.spices,
      MerchantType.petShop,
    },
    {
      MerchantType.bakery,
      MerchantType.sweets,
      MerchantType.cafe,
      MerchantType.restaurant,
    },
    {MerchantType.butcher, MerchantType.meat, MerchantType.seafood},
    {MerchantType.advertising},
    {
      MerchantType.fashion,
      MerchantType.clothing,
      MerchantType.shoes,
      MerchantType.accessories,
      MerchantType.perfumes,
      MerchantType.flowers,
    },
    {
      MerchantType.electronics,
      MerchantType.mobile,
      MerchantType.appliances,
      MerchantType.furniture,
      MerchantType.home,
      MerchantType.carwash,
      MerchantType.gas,
    },
    {MerchantType.fitness},
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesMerchantType(Merchant m, MerchantType selected) {
    if (m.type == selected) return true;
    for (final family in _typeFamilies) {
      if (family.contains(selected) && family.contains(m.type)) {
        return true;
      }
    }
    return false;
  }

  bool _matchesSearch(Merchant m) {
    if (_searchQuery.isEmpty) return true;
    final q = _searchQuery.toLowerCase();
    return m.name.toLowerCase().contains(q) ||
        (m.description?.toLowerCase().contains(q) ?? false) ||
        (m.address?.toLowerCase().contains(q) ?? false);
  }

  List<Merchant> _filterMerchants(
    List<Merchant> merchants,
    MerchantType? selectedType, {
    bool openOnly = false,
  }) {
    final bySearch = merchants
        .where(_matchesSearch)
        .where((m) => !openOnly || m.isOpenNow)
        .toList();
    if (selectedType == null) return bySearch;
    final exact = bySearch.where((m) => m.type == selectedType).toList();
    if (exact.isNotEmpty) return exact;
    return bySearch
        .where((m) => _matchesMerchantType(m, selectedType))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final selectedType = ref.watch(_selectedTypeProvider);
    final merchantsAsync = ref.watch(_merchantsFutureProvider);
    final featuredAsync = ref.watch(_featuredFutureProvider);

    final extra = GoRouterState.of(context).uri.queryParameters['type'];
    if (extra != _lastQueryType) {
      _lastQueryType = extra;
      final match = extra == null
          ? null
          : MerchantType.values.where((t) => t.name == extra).firstOrNull;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(_selectedTypeProvider.notifier).state = match;
        }
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          selectedType != null
              ? merchantTypeLabel(selectedType, l10n)
              : l10n.allMerchants,
        ),
        actions: [CartBadge(onTap: () => context.push('/market/cart'))],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_merchantsFutureProvider);
          ref.invalidate(_featuredFutureProvider);
        },
        child: ResponsiveContent(
          padding: const EdgeInsets.all(16),
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              AnimatedFadeIn(
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) =>
                      setState(() => _searchQuery = value.trim()),
                  decoration: InputDecoration(
                    hintText: l10n.searchMerchantsProducts,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.3),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              AnimatedFadeIn(
                delay: const Duration(milliseconds: 100),
                child: SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: PressableScale(
                          onTap: () =>
                              ref.read(_selectedTypeProvider.notifier).state =
                                  null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              gradient: selectedType == null
                                  ? const LinearGradient(
                                      colors: [
                                        AppColors.brandPurpleDeep,
                                        AppColors.brandViolet,
                                      ],
                                    )
                                  : null,
                              color: selectedType == null
                                  ? null
                                  : theme.colorScheme.surfaceContainerHighest
                                        .withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: selectedType == null
                                    ? Colors.transparent
                                    : theme.colorScheme.outlineVariant
                                          .withValues(alpha: 0.15),
                              ),
                            ),
                            child: Text(
                              l10n.all,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: selectedType == null
                                    ? Colors.white
                                    : theme.colorScheme.onSurfaceVariant,
                                fontWeight: selectedType == null
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ),
                      ...MerchantType.values.map(
                        (type) => Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: MerchantTypeChip(
                            type: type,
                            selected: selectedType == type,
                            onSelected: (_) =>
                                ref.read(_selectedTypeProvider.notifier).state =
                                    type,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              featuredAsync.when(
                data: (merchants) {
                  final filteredFeatured = _filterMerchants(
                    merchants,
                    selectedType,
                  );
                  if (filteredFeatured.isEmpty) return const SizedBox();
                  return AnimatedFadeIn(
                    delay: const Duration(milliseconds: 200),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.featured,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          // Grow with the text scale so the card content
                          // below the image never clips.
                          height: 250 * _textScaleFactor(context),
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: filteredFeatured.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 12),
                            itemBuilder: (context, index) {
                              final merchant = filteredFeatured[index];
                              return SizedBox(
                                width: 260,
                                child: MerchantCard(
                                  merchant: merchant,
                                  onTap: () => context.push(
                                    '/market/merchant/${merchant.id}',
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  );
                },
                loading: () => const SizedBox(
                  height: 250,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) => InlineRetryNotice(
                  message: appErrorMessage(AppLocalizations.of(context), error),
                  onRetry: () => ref.invalidate(_featuredFutureProvider),
                ),
              ),

              merchantsAsync.when(
                data: (merchants) {
                  final filteredMost = _filterMerchants(
                    merchants,
                    selectedType,
                  );
                  if (filteredMost.isEmpty) return const SizedBox();
                  final mostRequested = List<Merchant>.from(filteredMost)
                    ..sort((a, b) => b.rating.compareTo(a.rating));
                  final topRequested = mostRequested.take(10).toList();
                  return AnimatedFadeIn(
                    delay: const Duration(milliseconds: 250),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: AppColors.brandPurple.withValues(
                                  alpha: 0.1,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.trending_up_rounded,
                                color: AppColors.brandPurple,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              l10n.mostRequested,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 180,
                          child: _AnimatedMerchantCarousel(
                            merchants: topRequested,
                            onTap: (m) =>
                                context.push('/market/merchant/${m.id}'),
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  );
                },
                loading: () => const SizedBox(
                  height: 180,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) => InlineRetryNotice(
                  message: appErrorMessage(AppLocalizations.of(context), error),
                  onRetry: () => ref.invalidate(_featuredFutureProvider),
                ),
              ),

              AnimatedFadeIn(
                delay: const Duration(milliseconds: 280),
                child: PremiumDiscoveryTabs(
                  labels: [l10n.topRated, l10n.mostRequested, l10n.favorites],
                  icons: const [
                    Icons.star_rounded,
                    Icons.local_fire_department_rounded,
                    Icons.favorite_rounded,
                  ],
                  selectedIndex: _sortTab,
                  onSelected: _selectSortTab,
                ),
              ),
              const SizedBox(height: 16),
              AnimatedFadeIn(
                delay: const Duration(milliseconds: 300),
                child: Text(
                  l10n.allMerchants,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilterChip(
                  key: const Key('openNowFilterChip'),
                  label: Text(l10n.openNow),
                  selected: _openNowOnly,
                  onSelected: (v) => setState(() => _openNowOnly = v),
                ),
              ),
              const SizedBox(height: 8),

              merchantsAsync.when(
                data: (merchants) {
                  final filtered = _filterMerchants(
                    merchants,
                    selectedType,
                    openOnly: _openNowOnly,
                  );

                  if (filtered.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: PremiumEmptyState(
                        art: GenieKind.searchEmpty,
                        icon: Icons.store_outlined,
                        title: l10n.noMerchantsFound,
                        message: l10n.nearbyEmptyHint,
                      ),
                    );
                  }

                  final sorted = _sortedForTab(filtered);
                  if (_sortTab == 2 && _favoritesLoading) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (sorted.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: PremiumEmptyState(
                        art: _sortTab == 2
                            ? GenieKind.emptyFavorites
                            : GenieKind.merchantStore,
                        icon: Icons.store_outlined,
                        title: _sortTab == 2
                            ? l10n.noFavorites
                            : l10n.noMerchantsFound,
                        message: _sortTab == 2
                            ? l10n.noFavoritesMessage
                            : l10n.nearbyEmptyHint,
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final merchant in sorted)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: PremiumMerchantCard(
                            imageUrl: merchant.imageUrl,
                            emoji: merchantEmoji(merchant.type),
                            color: merchantTypeColor(merchant.type),
                            name: merchant.name,
                            typeLabel: merchantTypeLabel(merchant.type, l10n),
                            open: merchant.isOpenNow,
                            openLabel: merchant.isOpenNow
                                ? l10n.open
                                : l10n.closed,
                            rating: merchant.rating,
                            ratingCount: merchant.ratingCount,
                            ribbonLabel: merchant.isFeatured
                                ? l10n.featured
                                : merchant.isVerified
                                ? l10n.verified
                                : null,
                            deliveryLabel: merchant.deliveryAvailable
                                ? merchant.estimatedDeliveryMinutes != null
                                      ? '${merchant.estimatedDeliveryMinutes} '
                                            '${l10n.minutesShort}'
                                      : l10n.delivery
                                : null,
                            feeLabel: merchant.deliveryAvailable
                                ? (merchant.deliveryFee ?? 0) > 0
                                      ? '${formatMoney(merchant.deliveryFee)} '
                                            '${l10n.currencySymbol}'
                                      : l10n.freeDelivery
                                : null,
                            favoriteId: merchant.id,
                            onTap: () =>
                                context.push('/market/merchant/${merchant.id}'),
                          ),
                        ),
                    ],
                  );
                },
                loading: () => GridView.count(
                  crossAxisCount: ResponsiveGrid.columns(context),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.74,
                  children: const [
                    ShimmerCard(height: 200),
                    ShimmerCard(height: 200),
                    ShimmerCard(height: 200),
                    ShimmerCard(height: 200),
                  ],
                ),
                error: (e, _) => PremiumEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline_rounded,
                  title: l10n.error,
                  message: l10n.errorLoading,
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(_merchantsFutureProvider),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnimatedMerchantCarousel extends StatefulWidget {
  const _AnimatedMerchantCarousel({
    required this.merchants,
    required this.onTap,
  });

  final List<Merchant> merchants;
  final void Function(Merchant) onTap;

  @override
  State<_AnimatedMerchantCarousel> createState() =>
      _AnimatedMerchantCarouselState();
}

class _AnimatedMerchantCarouselState extends State<_AnimatedMerchantCarousel>
    with SingleTickerProviderStateMixin {
  late final PageController _controller;
  late final AnimationController _progress;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController(viewportFraction: 0.88);
    _progress = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    _progress.forward(from: 0);
    _startAutoScroll();
  }

  void _startAutoScroll() {
    Future.delayed(const Duration(seconds: 4), () {
      if (!mounted) return;
      final nextPage = (_current + 1) % widget.merchants.length;
      _controller.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOutCubic,
      );
      _progress.forward(from: 0);
      _startAutoScroll();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final page = (_controller.hasClients && _controller.position.haveDimensions)
        ? (_controller.page ?? _current.toDouble())
        : _current.toDouble();
    return Column(
      children: [
        Expanded(
          child: RepaintBoundary(
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.merchants.length,
              onPageChanged: (i) => setState(() => _current = i),
              itemBuilder: (context, index) {
                final merchant = widget.merchants[index];
                final distance = (page - index).abs();
                final scale = 1.0 - (distance.clamp(0.0, 1.0) * 0.07);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: AnimatedScale(
                    scale: scale,
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOut,
                    child: GestureDetector(
                      onTap: () => widget.onTap(merchant),
                      child: _MostRequestedCard(merchant: merchant),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < widget.merchants.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: AnimatedBuilder(
                    animation: _progress,
                    builder: (context, _) {
                      final double fill;
                      if (i < _current) {
                        fill = 1.0;
                      } else if (i == _current) {
                        fill = _progress.value;
                      } else {
                        fill = 0.0;
                      }
                      final alignment = isRtl
                          ? (i == _current
                                ? AlignmentDirectional.centerEnd
                                : AlignmentDirectional.centerStart)
                          : (i == _current
                                ? AlignmentDirectional.centerStart
                                : AlignmentDirectional.centerEnd);
                      return Stack(
                        children: [
                          Container(
                            height: 3,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.onSurfaceVariant
                                  .withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          Align(
                            alignment: alignment,
                            child: FractionallySizedBox(
                              widthFactor: fill,
                              child: Container(
                                height: 3,
                                decoration: BoxDecoration(
                                  color: AppColors.brandPurple,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MostRequestedCard extends StatelessWidget {
  const _MostRequestedCard({required this.merchant});

  final Merchant merchant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final typeColor = merchantTypeColor(merchant.type);
    final typeEmoji = merchantEmoji(merchant.type);
    final typeLabel = merchantTypeLabel(merchant.type, l10n);
    final hasImage = merchant.imageUrl != null && merchant.imageUrl!.isNotEmpty;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (pixelRatio * 560).round();

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: hasImage
                ? Image.network(
                    merchant.imageUrl!,
                    fit: BoxFit.cover,
                    cacheWidth: cacheWidth,
                    errorBuilder: (_, _, _) => _ImageFallback(
                      typeColor: typeColor,
                      typeEmoji: typeEmoji,
                    ),
                  )
                : _ImageFallback(typeColor: typeColor, typeEmoji: typeEmoji),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    typeColor.withValues(alpha: 0.30),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.45),
                    Colors.black.withValues(alpha: 0.82),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 10,
            left: 12,
            right: 12,
            // Wrap: the badges drop to a second line instead of
            // overflowing the card at large text scales.
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(typeEmoji, style: const TextStyle(fontSize: 12)),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Text(
                          typeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (merchant.isOpenNow)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.successLight,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      l10n.open,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (merchant.isVerified)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.infoLight,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isolateLtr(merchant.name),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    height: 1.15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            size: 14,
                            color: AppColors.rating,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            merchant.rating.toStringAsFixed(1),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (merchant.ratingCount > 0) ...[
                            const SizedBox(width: 4),
                            Text(
                              '(${merchant.ratingCount})',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.white.withValues(alpha: 0.75),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.delivery_dining_rounded,
                            size: 13,
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            merchant.estimatedDeliveryMinutes != null
                                ? '${merchant.estimatedDeliveryMinutes} ${l10n.minutesShort}'
                                : l10n.delivery,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (merchant.deliveryFee != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.payments_outlined,
                              size: 13,
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${formatMoney(merchant.deliveryFee)} ${l10n.currencySymbol}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback({required this.typeColor, required this.typeEmoji});

  final Color typeColor;
  final String typeEmoji;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            typeColor.withValues(alpha: 0.35),
            typeColor.withValues(alpha: 0.12),
          ],
        ),
      ),
      child: Center(
        child: Text(typeEmoji, style: const TextStyle(fontSize: 32)),
      ),
    );
  }
}

double _textScaleFactor(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.8);
