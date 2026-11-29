import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/admin/domain/entities/platform_intelligence.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

String _money(AppLocalizations l10n, double v) {
  final s = v == v.roundToDouble()
      ? v.toStringAsFixed(0)
      : v.toStringAsFixed(2);
  return '${l10n.currencySymbol} $s';
}

/// Total sales card: only real figures. GMV = delivered orders; commission
/// is what was settled, with the accrued (not yet settled) amount below.
class AdminHomeHero extends ConsumerWidget {
  const AdminHomeHero({super.key, required this.kpi});

  final PlatformKpiSummary kpi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final commission = ref.watch(commissionSummaryProvider).value;
    final earned = commission?.fulfilledCommission ?? 0;
    final accrued = commission?.pendingCommission ?? 0;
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
            l10n.adminHeroGmv,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              _money(l10n, kpi.totalGmv),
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
                  value: _money(l10n, earned),
                  label: l10n.kpiPlatformCommission,
                  sub: l10n.adminHeroAccrued,
                  sub2: _money(l10n, accrued),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: _Tile(
                  value: '${kpi.totalOrders}',
                  label: l10n.kpiTotalOrders,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: _Tile(
                  value: '${kpi.cancelledOrders}',
                  label: l10n.kpiCancelledOrders,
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
              style: const TextStyle(color: Colors.white70, fontSize: 10),
            ),
          if (sub2 != null)
            Text(
              sub2!,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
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
    final topups = ref.watch(adminTopupRequestsProvider).value;
    final pendingTopups =
        topups?.where((t) => t.status == 'pending').length ?? 0;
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
        const Color(0xFF6B7280),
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
                                        '${a.badge}',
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
