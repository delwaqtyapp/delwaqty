import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:delwaqty/features/admin/presentation/widgets/commission_labels.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/domain/entities/platform_intelligence.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Money in the admin finance tables, grouped by thousands.
///
/// This is the one grouped money formatter in the app, on purpose: these are
/// columns of large figures scanned rather than read one at a time, and
/// `1,234,567.00` is easier to scan than `1234567.00`. Customer figures go
/// through `formatMoney`, which does not group and says why in its own doc.
/// Unifying the two is a separate change with its own before/after; it is not
/// an oversight in either place.
String financeMoney(AppLocalizations l10n, double v) => l10n.amountWithCurrency(
  NumberFormat('#,##0.00', 'en').format(v),
  l10n.currencySymbol,
);

/// Rate with up to 2 decimals, trailing zeros dropped (4.5 -> 4.5, 3 -> 3).
String financeRate(double r) =>
    r.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

double _scale(BuildContext c) => MediaQuery.textScalerOf(c).scale(14) / 14 < 1
    ? 1
    : MediaQuery.textScalerOf(c).scale(14) / 14;

/// Card ink for the finance sections. AdminCard's surface follows
/// the theme, so the fixed light ink (textPrimary/textMuted) is
/// kept in light only; dark follows onSurface/onSurfaceVariant,
/// the AdminPageHeader pattern.
Color _financeInk(BuildContext c) {
  final theme = Theme.of(c);
  return theme.brightness == Brightness.dark
      ? theme.colorScheme.onSurface
      : AppColors.textPrimary;
}

Color _financeMuted(BuildContext c) {
  final theme = Theme.of(c);
  return theme.brightness == Brightness.dark
      ? theme.colorScheme.onSurfaceVariant
      : AppColors.textMuted;
}

/// Purple GMV hero with three real sub-figures. White icon and text.
class FinanceHero extends StatelessWidget {
  const FinanceHero({super.key, required this.revenue});

  final RevenueOverview revenue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [AppColors.brandViolet, AppColors.brandPurple],
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowFloat,
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.account_balance_wallet_rounded,
                color: Colors.white,
                size: 22,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  l10n.kpiTotalGmv,
                  style: t.bodyMedium?.copyWith(color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              financeMoney(l10n, revenue.totalGmv),
              style: t.headlineMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Builder(
            builder: (context) {
              final tiles = [
                _HeroTile(
                  value: financeMoney(l10n, revenue.totalCommission),
                  label: l10n.kpiPlatformCommission,
                ),
                _HeroTile(
                  value: financeMoney(l10n, revenue.commission3pct),
                  label: l10n.financeMerchantCommission,
                ),
                _HeroTile(
                  value: '${revenue.refundCount}',
                  label: l10n.returnsLabel,
                ),
              ];
              final stacked =
                  _scale(context) > 1.2 ||
                  MediaQuery.sizeOf(context).width < 340;
              if (stacked) {
                return Column(
                  children: [
                    for (final t in tiles) ...[
                      SizedBox(width: double.infinity, child: t),
                      if (t != tiles.last)
                        const SizedBox(height: AppSpacing.sm),
                    ],
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final t in tiles) ...[
                      Expanded(child: t),
                      if (t != tiles.last) const SizedBox(width: AppSpacing.sm),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HeroTile extends StatelessWidget {
  const _HeroTile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: t.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.labelSmall?.copyWith(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class FinanceKpi {
  const FinanceKpi(this.label, this.value, this.icon, this.color);
  final String label;
  final String value;
  final IconData icon;
  final Color color;
}

/// 2x2 KPI cards: gradient icon chip (white icon), value, label.
class FinanceKpiGrid extends StatelessWidget {
  const FinanceKpiGrid({super.key, required this.items});

  final List<FinanceKpi> items;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth > 600 ? 4 : 2;
        return GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: AppSpacing.md,
            crossAxisSpacing: AppSpacing.md,
            mainAxisExtent: 76 + 50 * _scale(context),
          ),
          children: [
            for (final k in items)
              AdminCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _IconChip(icon: k.icon, color: k.color, size: 34),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            k.value,
                            style: t.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: _financeInk(context),
                            ),
                          ),
                        ),
                        Text(
                          k.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.labelMedium?.copyWith(
                            color: _financeMuted(context),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _IconChip extends StatelessWidget {
  const _IconChip({required this.icon, required this.color, this.size = 44});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(color, Colors.black, 0.25)!,
            Color.lerp(color, Colors.black, 0.1)!,
          ],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
      ),
      child: Icon(icon, color: Colors.white, size: size * 0.5),
    );
  }
}

class FinanceTool {
  const FinanceTool({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.badge = 0,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final int badge;
}

/// Tools grid (3 columns on phones). The badge shows only when > 0.
class FinanceToolsGrid extends StatelessWidget {
  const FinanceToolsGrid({super.key, required this.tools});

  final List<FinanceTool> tools;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth > 600
            ? 6
            : (c.maxWidth < 340 || _scale(context) > 1.2 ? 2 : 3);
        return GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: AppSpacing.md,
            crossAxisSpacing: AppSpacing.md,
            mainAxisExtent: 88 + 40 * _scale(context),
          ),
          children: [
            for (final tool in tools)
              Semantics(
                container: true,
                button: true,
                label: tool.badge > 0
                    ? '${tool.label} (${tool.badge})'
                    : tool.label,
                onTap: tool.onTap,
                excludeSemantics: true,
                child: AdminCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.md,
                  ),
                  onTap: tool.onTap,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _IconChip(icon: tool.icon, color: tool.color),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              tool.label,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: t.labelMedium?.copyWith(
                                color: _financeInk(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (tool.badge > 0)
                        PositionedDirectional(
                          top: -AppSpacing.xs,
                          end: -AppSpacing.xs,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.errorLight,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusFull,
                              ),
                            ),
                            child: Text(
                              tool.badge > 99 ? '99+' : '${tool.badge}',
                              style: t.labelSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class FinanceSectionTitle extends StatelessWidget {
  const FinanceSectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: _financeInk(context),
        ),
      ),
    );
  }
}

/// Commission rules: totals row and the active rules (real data).
class FinanceRulesCard extends StatelessWidget {
  const FinanceRulesCard({super.key, required this.summary});

  final CommissionSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget stat(String label, double v, Color color) => Expanded(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                financeMoney(l10n, v),
                style: t.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
            Text(
              label,
              style: t.labelSmall?.copyWith(color: _financeMuted(context)),
            ),
          ],
        ),
      ),
    );
    return AdminCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              stat(
                l10n.total,
                summary.totalCommission,
                dark
                    ? Theme.of(context).colorScheme.primaryForeground
                    : AppColors.brandPurple,
              ),
              stat(
                l10n.pending,
                summary.pendingCommission,
                dark ? AppColors.warningDark : AppColors.warningTextLight,
              ),
              stat(
                l10n.realizedStat,
                summary.fulfilledCommission,
                dark ? AppColors.successDark : AppColors.successLight,
              ),
            ],
          ),
          if (summary.activeRules.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            Text(
              l10n.activeRulesCount(summary.activeRules.length),
              style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final rule in summary.activeRules.take(10))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: rule.rate > 0
                            ? AppColors.brandLavender
                            : AppColors.brandSoftGray,
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusFull,
                        ),
                      ),
                      child: Text(
                        '${financeRate(rule.rate)}%',
                        style: t.labelMedium?.copyWith(
                          color: rule.rate > 0
                              ? AppColors.brandPurple
                              : AppColors.textMutedStrong,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        commissionEntityLabel(
                          l10n,
                          rule.entityType,
                          rule.entityKey,
                        ),
                        style: t.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
