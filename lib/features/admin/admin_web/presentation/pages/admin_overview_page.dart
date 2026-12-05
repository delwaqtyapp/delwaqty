import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_overview.dart';
import 'package:delwaqty/features/admin/presentation/providers/admin_overview_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_kpi_card.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Admin overview (web): purple-gradient header hero with the headline
/// orders figure and glass summary strips, then GlassCard KPI cards for
/// the same live counters as before. Same provider, same data, same
/// routes — presentation only. While the counters load (or fail) the
/// hero shows a dash, never a misleading 0 (same rule as AdminHomeHero).
class AdminOverviewPage extends ConsumerWidget {
  const AdminOverviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final statsAsync = ref.watch(adminOverviewStatsProvider);
    // .value: null while loading or on error, so the hero can render
    // its dashes without a second subscription.
    final stats = statsAsync.value;

    final padding = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 32.0;
    return Padding(
      padding: EdgeInsets.all(padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _OverviewHero(stats: stats, l10n: l10n),
          const SizedBox(height: 20),
          Expanded(
            child: statsAsync.when(
              loading: () =>
                  AdminLoadingState(label: l10n.adminLoadingLiveStats),
              error: (error, _) => AdminErrorState(
                message: appErrorText(context, error),
                onRetry: () => ref.invalidate(adminOverviewStatsProvider),
              ),
              data: (loaded) => RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(adminOverviewStatsProvider);
                  await ref.read(adminOverviewStatsProvider.future);
                },
                child: _StatsGrid(stats: loaded, l10n: l10n),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Purple-gradient header: title + subtitle, the headline total-orders
/// figure, and glass summary strips for the other live counters.
class _OverviewHero extends StatelessWidget {
  const _OverviewHero({required this.stats, required this.l10n});

  final AdminOverviewStats? stats;
  final AppLocalizations l10n;

  String _fig(int? value) => value == null ? '—' : '$value';

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.d20),
      decoration: BoxDecoration(
        borderRadius: AppSpacing.borderRadiusCard,
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            AppColors.brandGradientStart,
            AppColors.brandGradientEnd,
            AppColors.brandPurpleDeep,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowFloat.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.adminDashboardOverview,
            style: AppTextStyles.headlineSmall.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.adminDashboardOverviewSubtitle,
            style: AppTextStyles.labelMedium.copyWith(
              color: Colors.white.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              _fig(stats?.orders),
              style: AppTextStyles.priceHero.copyWith(color: Colors.white),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            l10n.adminTotalOrders,
            style: AppTextStyles.labelMedium.copyWith(
              color: Colors.white.withValues(alpha: 0.85),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _SummaryStrip(
                icon: Icons.store_rounded,
                value: _fig(stats?.merchants),
                label: l10n.adminTotalMerchants,
              ),
              _SummaryStrip(
                icon: Icons.delivery_dining_rounded,
                value: _fig(stats?.drivers),
                label: l10n.adminActiveDrivers,
              ),
              _SummaryStrip(
                icon: Icons.home_repair_service_rounded,
                value: _fig(stats?.serviceBookings),
                label: l10n.adminServiceBookings,
              ),
              _SummaryStrip(
                icon: Icons.people_rounded,
                value: _fig(stats?.users),
                label: l10n.adminTotalUsers,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One glass strip inside the hero: icon + value + small Arabic label.
class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: AppSpacing.borderRadiusXl,
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: Colors.white),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                style: AppTextStyles.labelLarge.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                style: AppTextStyles.labelSmall.copyWith(
                  color: Colors.white.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.stats, required this.l10n});

  final AdminOverviewStats stats;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = _crossAxisCount(constraints.maxWidth);
        return GridView(
          physics: const AlwaysScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: 20,
            crossAxisSpacing: 20,
            // Height grows with the text scale so the value and the
            // wrapped Arabic label never overflow the card bottom.
            mainAxisExtent:
                116 *
                MediaQuery.textScalerOf(context)
                    .scale(1.0)
                    .clamp(1.0, 1.8)
                    .toDouble(),
          ),
          children: [
            AdminKpiCard(
              value: '${stats.users}',
              label: l10n.adminTotalUsers,
              icon: Icons.people_rounded,
              color: AppColors.brandBlue,
            ),
            AdminKpiCard(
              value: '${stats.merchants}',
              label: l10n.adminTotalMerchants,
              icon: Icons.store_rounded,
              color: AppColors.brandViolet,
            ),
            AdminKpiCard(
              value: '${stats.orders}',
              label: l10n.adminTotalOrders,
              icon: Icons.shopping_bag_rounded,
              color: AppColors.successLight,
            ),
            AdminKpiCard(
              value: '${stats.drivers}',
              label: l10n.adminActiveDrivers,
              icon: Icons.delivery_dining_rounded,
              color: AppColors.warningLight,
            ),
            AdminKpiCard(
              value: '${stats.serviceBookings}',
              label: l10n.adminServiceBookings,
              icon: Icons.home_repair_service_rounded,
              color: AppColors.brandCyan,
            ),
          ],
        );
      },
    );
  }

  int _crossAxisCount(double width) {
    if (width > 1200) return 5;
    if (width > 800) return 3;
    // A single column keeps the KPI value readable on phones.
    if (width < 480) return 1;
    return 2;
  }
}
