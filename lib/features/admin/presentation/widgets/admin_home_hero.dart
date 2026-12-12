import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/admin/domain/entities/platform_intelligence.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/financial/domain/entities/admin_financial_entities.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/utils/money_format.dart';

/// Pending top-ups for the badge: its own query, independent of the status
/// filter on the top-up page.
final adminPendingTopupCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final list = await ref
      .watch(adminFinancialRepositoryProvider)
      .listTopupRequests('pending');
  return list.length;
});

String _badge(int n) => n > 99 ? '99+' : '$n';

String _periodLabel(AppLocalizations l10n, AdminTimePeriod p) => switch (p) {
  AdminTimePeriod.today => l10n.periodToday,
  AdminTimePeriod.week => l10n.periodWeek,
  AdminTimePeriod.month => l10n.periodMonth,
  AdminTimePeriod.quarter => l10n.periodQuarter,
  AdminTimePeriod.all => l10n.periodAll,
};

/// Placeholder with the same footprint while the KPI loads.
class AdminHomeSkeleton extends StatelessWidget {
  const AdminHomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget box(double h) => Container(
      height: h,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(24),
      ),
    );
    return Column(children: [box(190), const SizedBox(height: 20), box(250)]);
  }
}

String _money(AppLocalizations l10n, double v) =>
    '${l10n.currencySymbol} ${formatMoney(v)}';

/// Total sales card: only real figures. GMV = delivered orders; commission
/// is what was settled, with the accrued (not yet settled) amount below.
class AdminHomeHero extends ConsumerWidget {
  const AdminHomeHero({super.key, required this.kpi});

  final PlatformKpiSummary kpi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final commissionAsync = ref.watch(commissionSummaryProvider);
    final commission = commissionAsync.value;
    final period = ref.watch(adminTimeFilterProvider).period;
    // No figure (loading, failed, or no revenue permission): show a dash,
    // never a misleading 0.
    final hasFigures = commission != null;
    String fig(double v) => hasFigures ? _money(l10n, v) : '\u2014';
    const deep = Color(0xFF4C2FD9);
    const light = Color(0xFF6C4CF5);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [light, deep],
        ),
        boxShadow: [
          BoxShadow(
            color: deep.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${l10n.adminHeroGmv} \u00B7 ${l10n.adminHeroDelivered}',
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          Text(
            _periodLabel(l10n, period),
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              fig(kpi.totalGmv),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 36,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: _Tile(
                  value: fig(commission?.fulfilledCommission ?? 0),
                  label: l10n.kpiPlatformCommission,
                  sub: l10n.adminHeroAccrued,
                  sub2: fig(commission?.pendingCommission ?? 0),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: _Tile(
                  value: '${kpi.totalOrders}',
                  label: l10n.kpiTotalOrders,
                  sub: l10n.adminHeroAllTime,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: _Tile(
                  value: '${kpi.cancelledOrders}',
                  label: l10n.kpiCancelledOrders,
                  sub: l10n.adminHeroAllTime,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.value, required this.label, this.sub, this.sub2});

  final String value;
  final String label;
  final String? sub;
  final String? sub2;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
          if (sub != null)
            Text(
              sub!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          if (sub2 != null)
            Text(
              sub2!,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}

class _Action {
  const _Action(this.label, this.icon, this.color, this.route, this.badge);
  final String label;
  final IconData icon;
  final Color color;
  final String route;
  final int badge;
}

/// Quick actions grid in the concept order, with real pending counts.
class AdminHomeQuickActions extends ConsumerWidget {
  const AdminHomeQuickActions({super.key, required this.kpi});

  final PlatformKpiSummary kpi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final pendingTopups = ref.watch(adminPendingTopupCountProvider).value ?? 0;
    final actions = [
      _Action(
        l10n.adminOrdersPage,
        Icons.receipt_long_rounded,
        const Color(0xFFFF9500),
        '/admin/orders',
        kpi.pendingOrders,
      ),
      _Action(
        l10n.adminDeliveries,
        Icons.local_shipping_rounded,
        const Color(0xFF34C759),
        '/admin/deliveries',
        0,
      ),
      _Action(
        l10n.adminVerifications,
        Icons.verified_user_outlined,
        const Color(0xFF8B5CF6),
        '/admin/verifications',
        kpi.pendingVerification,
      ),
      _Action(
        l10n.pendingTopups,
        Icons.swap_horiz_rounded,
        const Color(0xFF007AFF),
        '/admin/topup-requests',
        pendingTopups,
      ),
      _Action(
        l10n.liveTracking,
        Icons.map_outlined,
        const Color(0xFF00A99D),
        '/admin/live-tracking',
        0,
      ),
      _Action(
        l10n.complaints,
        Icons.warning_amber_rounded,
        const Color(0xFFFF3B30),
        '/admin/complaints',
        kpi.openComplaints,
      ),
      _Action(
        l10n.notifications,
        Icons.campaign_outlined,
        const Color(0xFF6C4CF5),
        '/admin/push-notifications',
        0,
      ),
      _Action(
        l10n.settings,
        Icons.tune_rounded,
        AppColors.textMuted,
        '/admin/settings',
        0,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.adminQuickActions,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: () => context.push('/admin/actions'),
              child: Text(l10n.adminAllActions),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth / 4;
              return Wrap(
                runSpacing: 14,
                children: [
                  for (final a in actions)
                    SizedBox(
                      width: w,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => context.push(a.route),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: a.color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Icon(a.icon, color: a.color),
                                ),
                                if (a.badge > 0)
                                  PositionedDirectional(
                                    top: -6,
                                    start: -6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.error,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        _badge(a.badge),
                                        style: TextStyle(
                                          color: theme.colorScheme.onError,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              a.label,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
