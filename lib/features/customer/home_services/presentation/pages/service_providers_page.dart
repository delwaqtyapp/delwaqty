import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/presentation/widgets/service_reviews_button.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/favorite_button.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/nav_pill_button.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/shared/widgets/horizontal_edge_fade.dart';

final _providersForTypeProvider =
    FutureProvider.family<List<ServiceProvider>, ServiceCategoryType>((
      ref,
      type,
    ) async {
      final repo = ref.watch(serviceBookingRepositoryProvider);
      return repo.getProviders(categoryType: type);
    });

class ServiceProvidersPage extends ConsumerStatefulWidget {
  const ServiceProvidersPage({super.key, this.initialType});

  final ServiceCategoryType? initialType;

  @override
  ConsumerState<ServiceProvidersPage> createState() =>
      _ServiceProvidersPageState();
}

class _ServiceProvidersPageState extends ConsumerState<ServiceProvidersPage> {
  late ServiceCategoryType _type =
      widget.initialType ?? ServiceCategoryType.plumbing;

  /// null: use the platform discovery radius (default 15 km).
  double? _radiusKm;

  /// null: all cities.
  String? _city;

  static const _radiusOptions = <double>[5, 10, 15, 25];

  @override
  void didUpdateWidget(covariant ServiceProvidersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialType != null &&
        widget.initialType != oldWidget.initialType) {
      _type = widget.initialType!;
    }
  }

  static String _cityKey(String? c) => (c ?? '').trim().toLowerCase();

  /// The pill bars grow with text scale so labels are not clipped; 48dp is
  /// the scale-1 height.
  static double _pillBarHeight(BuildContext context) =>
      48 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.5);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final location = ref.watch(userLocationProvider).value;
    final uLat = location?.latitude;
    final uLng = location?.longitude;
    final providersAsync = ref.watch(_providersForTypeProvider(_type));
    final platformRadius =
        ref.watch(discoveryRadiusKmProvider).asData?.value ??
        kDefaultDiscoveryRadiusKm;
    final radius = _radiusKm ?? platformRadius;

    return Scaffold(
      appBar: AppBar(
        title: Text(serviceTypeLabel(_type, l10n)),
        actions: [ServiceReviewsButton(categoryType: _type)],
      ),
      body: Column(
        children: [
          _buildCategoryBar(l10n),
          _buildRadiusBar(l10n, radius, platformRadius),
          if (providersAsync.asData != null)
            _buildCityBar(l10n, providersAsync.asData!.value),
          Expanded(
            child: providersAsync.when(
              loading: () => ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: 5,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, _) => const ShimmerCard(),
              ),
              error: (_, _) => PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline,
                title: l10n.error,
                message: l10n.errorLoading,
                actionLabel: l10n.retry,
                onAction: () =>
                    ref.invalidate(_providersForTypeProvider(_type)),
              ),
              data: (all) {
                // A chosen city narrows the list first; the distance rules
                // (radius, widening, no-coordinate places last) then apply.
                final providers = _city == null
                    ? all
                    : all.where((p) => _cityKey(p.city) == _city).toList();
                final placement = placeByDistance(
                  entries: [
                    for (final p in providers) ProviderDiscoveryEntry(p),
                  ],
                  originLat: uLat,
                  originLon: uLng,
                  radiusKm: radius,
                );
                // Strict filter (#947): on services a radius pill means
                // exactly that radius, no widening. No-coordinate places
                // stay at the end. Widening is home-nearby only.
                final visible = [
                  for (final e in placement.entries)
                    if ((placement.distanceKm[discoveryKey(e)] ?? 0) <= radius)
                      (e as ProviderDiscoveryEntry).provider,
                ];
                if (visible.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.trackSearching,
                    icon: Icons.person_search_rounded,
                    title: l10n.noProvidersFound,
                    message: l10n.noProvidersNearby,
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final provider = visible[index];
                    final dist =
                        placement.distanceKm['p:${provider.id}'] ??
                        double.infinity;
                    return AnimatedFadeIn(
                      delay: Duration(milliseconds: index * 50),
                      child: _ProviderCard(
                        provider: provider,
                        distanceKm: dist,
                        onTap: () => context.push(
                          '/home-services/category/${_type.name}',
                          extra: provider,
                        ),
                        onReviewsTap: () => context.push(
                          '/home-services/reviews/${_type.name}',
                          extra: provider,
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryBar(AppLocalizations l10n) {
    final categories = ServiceCategoryType.values
        .where((t) => t != ServiceCategoryType.other)
        .toList();
    return SizedBox(
      height: _pillBarHeight(context),
      child: HorizontalEdgeFade(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          itemCount: categories.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final type = categories[index];
            final selected = type == _type;
            return NavPillButton(
              icon: _categoryIcon(type),
              label: serviceTypeLabel(type, l10n),
              isSelected: selected,
              onTap: () => setState(() {
                _type = type;
                _city = null;
              }),
              colorScheme: Theme.of(context).colorScheme,
            );
          },
        ),
      ),
    );
  }

  Widget _buildRadiusBar(
    AppLocalizations l10n,
    double radius,
    double platformRadius,
  ) {
    final options = <double>{..._radiusOptions, platformRadius}.toList()
      ..sort();
    String label(double r) =>
        '${r == r.roundToDouble() ? r.round() : r} ${l10n.km}';
    return SizedBox(
      height: _pillBarHeight(context),
      child: HorizontalEdgeFade(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(
            children: [
              Text(l10n.searchRadius, style: AppTextStyles.labelLarge),
              const SizedBox(width: 10),
              for (final r in options) ...[
                NavPillButton(
                  icon: r == radius
                      ? Icons.my_location_rounded
                      : Icons.circle_outlined,
                  label: label(r),
                  isSelected: radius == r,
                  onTap: () => setState(() => _radiusKm = r),
                  colorScheme: Theme.of(context).colorScheme,
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// "All" plus one pill per city the loaded providers are in. Hidden when
  /// there is nothing to choose between.
  Widget _buildCityBar(AppLocalizations l10n, List<ServiceProvider> all) {
    final names = <String, String>{};
    for (final p in all) {
      final k = _cityKey(p.city);
      if (k.isNotEmpty) names.putIfAbsent(k, () => p.city!.trim());
    }
    if (names.length < 2) return const SizedBox.shrink();
    return SizedBox(
      height: _pillBarHeight(context),
      child: HorizontalEdgeFade(
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          children: [
            NavPillButton(
              icon: Icons.public_rounded,
              label: l10n.all,
              isSelected: _city == null,
              onTap: () => setState(() => _city = null),
              colorScheme: Theme.of(context).colorScheme,
            ),
            for (final e in names.entries) ...[
              const SizedBox(width: 6),
              NavPillButton(
                icon: Icons.location_city_rounded,
                label: e.value,
                isSelected: _city == e.key,
                onTap: () => setState(() => _city = e.key),
                colorScheme: Theme.of(context).colorScheme,
              ),
            ],
          ],
        ),
      ),
    );
  }

  IconData _categoryIcon(ServiceCategoryType type) => switch (type) {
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
}

String _distanceText(BuildContext context, double km) {
  final l10n = AppLocalizations.of(context);
  final d = formatDistance(km);
  return d.meters
      ? l10n.homeDistanceMeters(d.value)
      : l10n.homeDistanceKm(d.value);
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.provider,
    required this.distanceKm,
    required this.onTap,
    required this.onReviewsTap,
  });

  final ServiceProvider provider;
  final double distanceKm;
  final VoidCallback onTap;
  final VoidCallback onReviewsTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: cs.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: provider.profileImageUrl != null
                    ? Image.network(
                        provider.profileImageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            _avatarFallback(context, provider.name),
                      )
                    : _avatarFallback(context, provider.name),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            provider.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (provider.isVerified) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified_rounded,
                            size: 16,
                            color: AppColors.brandPurple,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 15,
                          color: AppColors.rating,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          provider.rating.toStringAsFixed(1),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (distanceKm.isFinite) ...[
                          const SizedBox(width: 8),
                          Icon(
                            Icons.place_outlined,
                            size: 14,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            _distanceText(context, distanceKm),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (provider.hourlyRate != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${formatMoney(provider.hourlyRate)} ${AppLocalizations.of(context).currencySymbol}${AppLocalizations.of(context).perHour}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FavoriteButton(
                    targetId: provider.id,
                    type: FavoriteType.provider,
                    size: 22,
                  ),
                  ServiceReviewsButton(
                    categoryType: provider.categoryType,
                    tooltipLabel: AppLocalizations.of(context).rateService,
                    onPressedOverride: onReviewsTap,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _avatarFallback(BuildContext context, String name) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Text(
        name.isNotEmpty ? name.characters.first : '?',
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.bold,
          color: cs.primary,
        ),
      ),
    );
  }
}
