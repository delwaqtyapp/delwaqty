import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/features/customer/home_services/presentation/widgets/service_reviews_button.dart';

final _categoriesProvider = FutureProvider<List<ServiceCategory>>((ref) async {
  final repo = ref.watch(serviceBookingRepositoryProvider);
  return repo.getCategories();
});

class HomeServicesPage extends ConsumerWidget {
  const HomeServicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final categoriesAsync = ref.watch(_categoriesProvider);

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
        onRefresh: () async => ref.invalidate(_categoriesProvider),
        child: categoriesAsync.when(
          loading: () => _buildLoadingSkeleton(context),
          error: (_, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 80),
              PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline,
                title: l10n.error,
                message: l10n.errorLoading,
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(_categoriesProvider),
              ),
            ],
          ),
          data: (categories) {
            if (categories.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 80),
                  PremiumEmptyState(
                    art: GenieKind.trackSearching,
                    icon: Icons.home_repair_service_outlined,
                    title: l10n.noResults,
                    message: l10n.nearbyEmptyHint,
                  ),
                ],
              );
            }
            return _buildCategoryGrid(context, categories);
          },
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: GridView.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          mainAxisExtent: _tileExtent(context),
        ),
        itemCount: 8,
        itemBuilder: (_, _) => const ShimmerCard(),
      ),
    );
  }

  // Row height grows with the text scale so two-line Arabic category
  // names never crop inside the card.
  static double _tileExtent(BuildContext context) =>
      140 *
      MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.8).toDouble();

  Widget _buildCategoryGrid(
    BuildContext context,
    List<ServiceCategory> categories,
  ) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: GridView.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          mainAxisExtent: _tileExtent(context),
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
      ),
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
