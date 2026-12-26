import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_directory_repository.dart';
import 'package:delwaqty/features/customer/home_services/presentation/widgets/pharmacy_card.dart';
import 'package:delwaqty/features/customer/home_services/presentation/widgets/service_card.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/features/customer/home_services/presentation/widgets/service_reviews_button.dart';

final _categoriesProvider = FutureProvider<List<ServiceCategory>>((ref) async {
  final repo = ref.watch(serviceBookingRepositoryProvider);
  return repo.getCategories();
});

final _serviceDirectoryProvider = FutureProvider<List<ServiceDirectoryEntry>>((
  ref,
) async {
  final location = ref.watch(userLocationProvider).value;
  return ref
      .watch(serviceDirectoryRepositoryProvider)
      .load(latitude: location?.latitude, longitude: location?.longitude);
});

/// The Services hub (2026-12-19).
///
/// The list at the top is the approved frame: pharmacies and service
/// providers in one order, nearest first, a pharmacy row carrying a map and a
/// service row carrying a pin. The trade grid below it is the hub's existing
/// content, kept because it is the only route into a trade's booking flow.
class HomeServicesPage extends ConsumerStatefulWidget {
  const HomeServicesPage({super.key});

  @override
  ConsumerState<HomeServicesPage> createState() => _HomeServicesPageState();
}

class _HomeServicesPageState extends ConsumerState<HomeServicesPage> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final categoriesAsync = ref.watch(_categoriesProvider);
    final directoryAsync = ref.watch(_serviceDirectoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.homeServices,
          style: context.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        centerTitle: false,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_categoriesProvider);
          ref.invalidate(_serviceDirectoryProvider);
        },
        child: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.screenHorizontalPadding,
            AppSpacing.d12,
            AppSpacing.screenHorizontalPadding,
            AppSpacing.d24,
          ),
          children: [
            Text(
              l10n.servicesDirectorySubtitle,
              style: AppTextStyles.bodySmall.copyWith(
                color: HomeGlass.onGlassSecondary(dark),
              ),
            ),
            const SizedBox(height: AppSpacing.d12),
            TextField(
              controller: _search,
              onChanged: (value) => setState(() => _query = value.trim()),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.servicesDirectorySearchHint,
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: HomeGlass.chipTint(dark),
                border: OutlineInputBorder(
                  borderRadius: AppSpacing.borderRadiusPill,
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.d16,
                  vertical: AppSpacing.d12,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.d16),
            directoryAsync.when(
              loading: () => Column(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    const ShimmerCard(),
                    const SizedBox(height: ServiceCardMetrics.gapBetweenCards),
                  ],
                ],
              ),
              error: (_, _) => PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline,
                title: l10n.error,
                message: l10n.errorLoading,
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(_serviceDirectoryProvider),
              ),
              data: (all) => _directory(context, l10n, dark, all),
            ),
            const SizedBox(height: AppSpacing.d24),
            Text(
              l10n.homeServices,
              style: AppTextStyles.titleMedium.copyWith(
                color: HomeGlass.onGlass(dark),
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: AppSpacing.d12),
            categoriesAsync.when(
              loading: () => const ShimmerCard(),
              error: (_, _) => PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline,
                title: l10n.error,
                message: l10n.errorLoading,
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(_categoriesProvider),
              ),
              data: (categories) => _categoryGrid(context, l10n, categories),
            ),
          ],
        ),
      ),
    );
  }

  Widget _directory(
    BuildContext context,
    AppLocalizations l10n,
    bool dark,
    List<ServiceDirectoryEntry> all,
  ) {
    final query = _query.toLowerCase();
    final rows = query.isEmpty
        ? all
        : all
              .where(
                (e) =>
                    e.name.toLowerCase().contains(query) ||
                    (e.address ?? '').toLowerCase().contains(query),
              )
              .toList();

    if (rows.isEmpty) {
      return PremiumEmptyState(
        art: GenieKind.trackSearching,
        icon: Icons.home_repair_service_outlined,
        title: l10n.noResults,
        message: l10n.nearbyServiceEmptyHint,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in rows) ...[
          if (entry.isPharmacy)
            PharmacyCard(
              entry: entry,
              openLabel: l10n.servicesOpenNow,
              closedLabel: l10n.servicesClosedNow,
              directionsLabel: l10n.servicesDirections,
              callLabel: l10n.servicesCall,
              callWithNumber: l10n.servicesCallWithNumber,
              noteLabel: l10n.servicesPharmacyPhoneNote,
            )
          else
            ServiceCard(
              entry: entry,
              openLabel: l10n.servicesOpenNow,
              closedLabel: l10n.servicesClosedNow,
              callLabel: l10n.servicesCall,
            ),
          const SizedBox(height: ServiceCardMetrics.gapBetweenCards),
        ],
        Row(
          children: [
            Icon(
              Icons.info_outline,
              size: AppSpacing.d16,
              color: HomeGlass.onGlassSecondary(dark),
            ),
            const SizedBox(width: AppSpacing.d8),
            Expanded(
              child: Text(
                l10n.servicesMapNote,
                style: AppTextStyles.labelXSmall.copyWith(
                  color: HomeGlass.onGlassSecondary(dark),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _categoryGrid(
    BuildContext context,
    AppLocalizations l10n,
    List<ServiceCategory> categories,
  ) {
    if (categories.isEmpty) {
      return PremiumEmptyState(
        art: GenieKind.trackSearching,
        icon: Icons.home_repair_service_outlined,
        title: l10n.noResults,
        message: l10n.nearbyServiceEmptyHint,
      );
    }
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 1.8)
        .toDouble();
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        mainAxisExtent: 140 * textScale,
      ),
      itemCount: categories.length,
      itemBuilder: (context, index) {
        final category = categories[index];
        return _CategoryCard(
          category: category,
          onTap: () =>
              context.push('/home-services/providers/${category.type.name}'),
        );
      },
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.category, required this.onTap});

  final ServiceCategory category;
  final VoidCallback onTap;

  Color _categoryColor() => switch (category.type) {
    ServiceCategoryType.plumbing => AppColors.serviceHome,
    ServiceCategoryType.electrical => AppColors.serviceElectronics,
    ServiceCategoryType.carpentry => AppColors.serviceBakery,
    ServiceCategoryType.acMaintenance => AppColors.serviceSeafood,
    ServiceCategoryType.painting => AppColors.serviceFashion,
    ServiceCategoryType.cleaning => AppColors.serviceDelivery,
    ServiceCategoryType.pestControl => AppColors.serviceGas,
    ServiceCategoryType.applianceRepair => AppColors.serviceAppliances,
    ServiceCategoryType.pipeChange => AppColors.serviceGrocery,
    ServiceCategoryType.plastering => AppColors.serviceFurniture,
    ServiceCategoryType.carpetCleaning => AppColors.serviceCafe,
    ServiceCategoryType.dishRepair => AppColors.serviceElectronics,
    ServiceCategoryType.teacher => AppColors.infoLight,
    ServiceCategoryType.doctor => AppColors.errorLight,
    ServiceCategoryType.nurse => AppColors.successLight,
    ServiceCategoryType.barber => AppColors.brandViolet,
    ServiceCategoryType.other => AppColors.serviceMore,
  };

  IconData _categoryIcon() => switch (category.type) {
    ServiceCategoryType.plumbing => Icons.plumbing_rounded,
    ServiceCategoryType.electrical => Icons.electrical_services_rounded,
    ServiceCategoryType.carpentry => Icons.carpenter_rounded,
    ServiceCategoryType.acMaintenance => Icons.ac_unit_rounded,
    ServiceCategoryType.painting => Icons.format_paint_rounded,
    ServiceCategoryType.cleaning => Icons.cleaning_services_rounded,
    ServiceCategoryType.pestControl => Icons.bug_report_rounded,
    ServiceCategoryType.applianceRepair => Icons.build_rounded,
    ServiceCategoryType.pipeChange => Icons.settings_input_component_rounded,
    ServiceCategoryType.plastering => Icons.format_color_fill_rounded,
    ServiceCategoryType.carpetCleaning => Icons.local_laundry_service_rounded,
    ServiceCategoryType.dishRepair => Icons.satellite_alt_rounded,
    ServiceCategoryType.teacher => Icons.school_rounded,
    ServiceCategoryType.doctor => Icons.medical_services_rounded,
    ServiceCategoryType.nurse => Icons.health_and_safety_rounded,
    ServiceCategoryType.barber => Icons.content_cut_rounded,
    ServiceCategoryType.other => Icons.home_repair_service_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final color = _categoryColor();
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final name = isRtl ? category.nameAr : category.nameEn;

    return AnimatedFadeIn(
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: color.withValues(alpha: 0.2)),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                        colors: [
                          color.withValues(alpha: 0.38),
                          color.withValues(alpha: 0.15),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: color.withValues(alpha: 0.25)),
                    ),
                    child: Icon(_categoryIcon(), color: color, size: 28),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height:
                        20 *
                        MediaQuery.textScalerOf(context)
                            .scale(1.0)
                            .clamp(1.0, 1.8)
                            .toDouble(),
                    child: Center(
                      child: Text(
                        name,
                        style: AppTextStyles.labelLarge.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onSurface,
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
            Positioned(
              top: 4,
              right: 4,
              child: ServiceReviewsButton(
                categoryType: category.type,
                iconSize: 20,
                tooltipLabel: AppLocalizations.of(context).rateService,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
