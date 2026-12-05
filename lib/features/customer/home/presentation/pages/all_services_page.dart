import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/data/repositories/cached_service_booking_repository.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/pressable_scale.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

sealed class _GridItem {
  const _GridItem();
}

class _PlatformGridItem extends _GridItem {
  const _PlatformGridItem(this.category);
  final PlatformCategory category;
}

class _BookingGridItem extends _GridItem {
  const _BookingGridItem(this.service);
  final ServiceCategory service;
}

final _allCategoriesProvider = FutureProvider<List<_GridItem>>((ref) async {
  List<PlatformCategory> platformCategories = const [];
  try {
    platformCategories = await ref.watch(activeCategoriesProvider.future);
  } catch (_) {
    platformCategories = const [];
  }
  final sortedPlatform = [...platformCategories]
    ..sort((a, b) => categoryRank(a.name).compareTo(categoryRank(b.name)));

  final repo = ref.watch(cachedServiceBookingRepositoryProvider);
  final all = await repo.getCategories();
  final sortedServices = [...all]
    ..sort(
      (a, b) =>
          serviceCategoryRank(a.type).compareTo(serviceCategoryRank(b.type)),
    );

  return [
    for (final c in sortedPlatform) _PlatformGridItem(c),
    for (final s in sortedServices) _BookingGridItem(s),
  ];
});

class AllServicesPage extends ConsumerStatefulWidget {
  const AllServicesPage({super.key});

  @override
  ConsumerState<AllServicesPage> createState() => _AllServicesPageState();
}

class _AllServicesPageState extends ConsumerState<AllServicesPage> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(String query, List<String> haystacks) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return haystacks.any((h) => h.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final servicesAsync = ref.watch(_allCategoriesProvider);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.allServices,
          style: AppTextStyles.titleMedium.copyWith(
            fontWeight: FontWeight.w800,
            color: cs.onPrimary,
          ),
        ),
        foregroundColor: cs.onPrimary,
        backgroundColor: AppColors.brandPurple,
        scrolledUnderElevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.brandGradientStart,
                AppColors.brandGradientEnd,
              ],
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
            ),
          ),
        ),
      ),
      body: servicesAsync.when(
        loading: () => GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 14,
            crossAxisSpacing: 12,
            mainAxisExtent: 132,
          ),
          itemCount: 6,
          itemBuilder: (_, _) => const ShimmerCard(height: 100),
        ),
        error: (_, _) => PremiumEmptyState(
          art: GenieKind.error,
          icon: Icons.error_outline_rounded,
          title: l10n.error,
          message: l10n.errorLoading,
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(_allCategoriesProvider),
        ),
        data: (items) {
          final platformItems = items.whereType<_PlatformGridItem>().toList();
          final bookingItems = items.whereType<_BookingGridItem>().toList();
          if (platformItems.isEmpty && bookingItems.isEmpty) {
            return PremiumEmptyState(
              art: GenieKind.trackSearching,
              icon: Icons.apps_outlined,
              title: l10n.noResults,
              message: l10n.nearbyEmptyHint,
            );
          }
          final filteredPlatform = platformItems.where((item) {
            final category = item.category;
            return _matches(_query, [
              category.name,
              category.nameAr ?? '',
              category.nameEn ?? '',
              category.displayName(rtl),
            ]);
          }).toList();
          final filteredBooking = bookingItems.where((item) {
            final service = item.service;
            return _matches(_query, [
              service.nameAr,
              service.nameEn,
              service.type.name,
              serviceTypeLabel(service.type, l10n),
            ]);
          }).toList();
          if (filteredPlatform.isEmpty && filteredBooking.isEmpty) {
            return Column(
              children: [
                _searchField(context),
                Expanded(
                  child: PremiumEmptyState(
                    art: GenieKind.trackSearching,
                    icon: Icons.search_off_rounded,
                    title: l10n.noResultsFound,
                    message: l10n.nearbyEmptyHint,
                  ),
                ),
              ],
            );
          }
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _searchField(context)),
              if (filteredPlatform.isNotEmpty) ...[
                _sectionHeader(
                  context,
                  l10n.mainCategories,
                  filteredPlatform.length,
                ),
                _gridSliver(context, filteredPlatform, (index) {
                  final item = filteredPlatform[index];
                  return _buildPlatformTile(context, item.category);
                }),
                const SliverToBoxAdapter(child: SizedBox(height: 8)),
              ],
              if (filteredBooking.isNotEmpty) ...[
                _sectionHeader(
                  context,
                  l10n.bookingServices,
                  filteredBooking.length,
                ),
                _gridSliver(context, filteredBooking, (index) {
                  final item = filteredBooking[index];
                  final label = rtl ? item.service.nameAr : item.service.nameEn;
                  return _buildServiceTile(
                    context,
                    service: item.service,
                    icon: serviceCategoryIcon(item.service.type),
                    label: label,
                    onTap: () => context.push(
                      '/home-services/providers/${item.service.type.name}',
                    ),
                  );
                }),
                const SliverToBoxAdapter(child: SizedBox(height: 8)),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],
          );
        },
      ),
    );
  }

  Widget _searchField(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.d12,
          vertical: AppSpacing.d4,
        ),
        child: Row(
          children: [
            const Icon(
              Icons.search_rounded,
              size: AppSpacing.d20,
              color: AppColors.brandPurple,
            ),
            const SizedBox(width: AppSpacing.d8),
            Expanded(
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  hintText: l10n.searchHintServices,
                  hintStyle: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            if (_query.isNotEmpty)
              IconButton(
                onPressed: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
                tooltip: l10n.clear,
                icon: Icon(
                  Icons.close_rounded,
                  size: AppSpacing.d20,
                  color: cs.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title, int count) {
    final cs = Theme.of(context).colorScheme;
    return SliverToBoxAdapter(
      child: AnimatedFadeIn(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Row(
            children: [
              Container(
                width: AppSpacing.d4,
                height: AppSpacing.d20,
                decoration: const BoxDecoration(
                  color: AppColors.brandPurple,
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppSpacing.d4),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.d8),
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyles.titleMedium.copyWith(
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface,
                  ),
                ),
              ),
              Text(
                '$count',
                style: AppTextStyles.labelXSmall.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _gridSliver(
    BuildContext context,
    List<_GridItem> items,
    Widget Function(int index) builder,
  ) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      sliver: SliverGrid(
        gridDelegate: adaptiveServiceGridDelegate(context),
        delegate: SliverChildBuilderDelegate(
          (context, index) => builder(index),
          childCount: items.length,
        ),
      ),
    );
  }

  Widget _buildPlatformTile(BuildContext context, PlatformCategory category) {
    final combinedName =
        '${category.name} ${category.nameAr ?? ''} ${category.nameEn ?? ''}';
    final serviceType = categoryNameToServiceType(combinedName);
    final merchantType = categoryNameToMerchantType(category.name);
    final label = category.displayName(
      Directionality.of(context) == TextDirection.rtl,
    );
    final icon = serviceType != null
        ? serviceCategoryIcon(serviceType)
        : merchantCategoryIcon(combinedName);
    // Same image source as the home services strip: the admin-managed
    // category image first, then the curated photo for the category.
    final fallbackUrl = serviceType != null
        ? defaultServiceImageUrl(serviceType)
        : defaultCategoryImageUrl(combinedName);
    return _GlassGridTile(
      label: label,
      icon: icon,
      imageUrl: category.imageUrl,
      assetImagePath: merchantCategoryAsset(combinedName),
      fallbackImageUrl: fallbackUrl,
      onTap: () {
        if (merchantType == MerchantType.home ||
            category.name.trim().toLowerCase() == 'home services') {
          context.push('/home-services');
          return;
        }
        final typeParam = merchantType?.name ?? 'other';
        context.push('/market?type=$typeParam');
      },
    );
  }

  Widget _buildServiceTile(
    BuildContext context, {
    required ServiceCategory service,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return _GlassGridTile(
      label: label,
      icon: icon,
      // Same image source as the home services strip: the stored service
      // icon first, then the curated photo for the service type.
      imageUrl: service.iconUrl,
      fallbackImageUrl: defaultServiceImageUrl(service.type),
      onTap: onTap,
    );
  }
}

class _GlassGridTile extends StatelessWidget {
  const _GlassGridTile({
    required this.label,
    required this.icon,
    required this.onTap,
    this.imageUrl,
    this.assetImagePath,
    this.fallbackImageUrl,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final String? imageUrl;
  final String? assetImagePath;
  final String? fallbackImageUrl;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ts = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 1.8)
        .toDouble();
    return PressableScale(
      onTap: onTap,
      child: GlassCard(
        padding: const EdgeInsets.all(AppSpacing.d8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Category3dTileIcon(
              color: AppColors.brandPurple,
              icon: icon,
              networkImageUrl: imageUrl,
              assetImagePath: assetImagePath,
              fallbackImageUrl: fallbackImageUrl,
              size: AppSpacing.d56,
            ),
            const SizedBox(height: AppSpacing.d8),
            SizedBox(
              height: AppSpacing.d20 * ts,
              child: Center(
                child: Text(
                  label,
                  style: AppTextStyles.labelSmall.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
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

/// Grid delegate for the all-services grid. Column count adapts to width
/// and text scale: large text needs wider tiles, so a small screen at 2.0x
/// drops from 3 columns to 2 instead of squeezing labels into unreadable
/// slivers. Row height grows with the text scale so long Arabic service
/// names on two lines never crop.
SliverGridDelegateWithFixedCrossAxisCount adaptiveServiceGridDelegate(
  BuildContext context,
) {
  final ts = MediaQuery.textScalerOf(context)
      .scale(1.0)
      .clamp(1.0, 1.8)
      .toDouble();
  // A zero width (tests that override MediaQuery without a size) keeps
  // the historical 3-column layout.
  final width = MediaQuery.sizeOf(context).width;
  final minTileWidth = 110.0 * ts;
  final available = width - 32; // horizontal padding
  final columns = width <= 0
      ? 3
      : (available / minTileWidth).floor().clamp(1, 3);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    mainAxisSpacing: 14,
    crossAxisSpacing: 12,
    mainAxisExtent: 132 * ts,
  );
}
