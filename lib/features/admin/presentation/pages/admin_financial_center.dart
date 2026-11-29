import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/features/admin/domain/entities/platform_intelligence.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class AdminFinancialCenter extends ConsumerWidget {
  const AdminFinancialCenter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final revenueAsync = ref.watch(revenueBreakdownProvider);
    final commissionAsync = ref.watch(commissionSummaryProvider);
    final revenueOverviewAsync = ref.watch(revenueOverviewProvider(null));

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(l10n.adminFinancialCenter),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(revenueBreakdownProvider);
              ref.invalidate(commissionSummaryProvider);
              ref.invalidate(revenueOverviewProvider);
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(revenueBreakdownProvider);
          ref.invalidate(commissionSummaryProvider);
          ref.invalidate(revenueOverviewProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 68,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  children: [
                    _FinanceQuickAction(
                      icon: Icons.menu_book_rounded,
                      label: l10n.adminTransactionLedger,
                      color: const Color(0xFFFF9500),
                      onTap: () => context.push('/admin/transaction-ledger'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.percent_rounded,
                      label: l10n.adminCommissions,
                      color: const Color(0xFF5B3DF0),
                      onTap: () => context.push('/admin/commissions'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.account_balance_wallet_rounded,
                      label: l10n.adminWalletIntelligence,
                      color: const Color(0xFFAF52DE),
                      onTap: () => context.push('/admin/wallet-intelligence'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.swap_horiz_rounded,
                      label: l10n.pendingTopups,
                      color: const Color(0xFF34C759),
                      onTap: () => context.push('/admin/topup-requests'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.payments_rounded,
                      label: l10n.adminPayoutRequests,
                      color: const Color(0xFF34C759),
                      onTap: () => context.push('/admin/payout-requests'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.currency_exchange_rounded,
                      label: l10n.adminRefundRequests,
                      color: const Color(0xFFFF9500),
                      onTap: () => context.push('/admin/refund-requests'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.receipt_long_rounded,
                      label: l10n.regionalCollections,
                      color: const Color(0xFF00C7BE),
                      onTap: () => context.push('/admin/collections'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.account_balance_rounded,
                      label: l10n.settlements,
                      color: const Color(0xFFFF3B30),
                      onTap: () => context.push('/admin/settlements'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.shield_rounded,
                      label: l10n.graceManagement,
                      color: const Color(0xFF5B3DF0),
                      onTap: () => context.push('/admin/grace-management'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.wallet_rounded,
                      label: l10n.receivingAccounts,
                      color: const Color(0xFFFF9500),
                      onTap: () => context.push('/admin/receiving-wallets'),
                    ),
                    _FinanceQuickAction(
                      icon: Icons.add_card_rounded,
                      label: l10n.topUpAccount,
                      color: const Color(0xFF34C759),
                      onTap: () => _showDirectTopupDialog(context, ref),
                    ),
                    if (ref.watch(adminIsOwnerProvider).value ?? false)
                      _FinanceQuickAction(
                        icon: Icons.tune_rounded,
                        label: l10n.adjustWallet,
                        color: const Color(0xFFAF52DE),
                        onTap: () => _showAdjustWalletDialog(context, ref),
                      ),
                    if (ref.watch(adminIsOwnerProvider).value ?? false)
                      _FinanceQuickAction(
                        icon: Icons.public_rounded,
                        label: l10n.globalFinancialAudit,
                        color: const Color(0xFF5B3DF0),
                        onTap: () => context.push('/admin/owner-dashboard'),
                      ),
                  ],
                ),
              ),
              AnimatedFadeIn(
                child: revenueAsync.when(
                  loading: () => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: AppLoaderCircular(),
                    ),
                  ),
                  error: (e, _) => PremiumCard(
                    child: PremiumEmptyState(
                      art: GenieKind.error,
                      icon: Icons.error_outline_rounded,
                      title: l10n.error,
                      message: l10n.errorLoadingMetrics,
                      actionLabel: l10n.retry,
                      onAction: () => ref.invalidate(revenueBreakdownProvider),
                    ),
                  ),
                  data: (revenue) => _buildRevenueHero(revenue, cs, context),
                ),
              ),
              const SizedBox(height: 24),
              AnimatedFadeIn(
                delay: const Duration(milliseconds: 100),
                child: Text(
                  l10n.revenueSummary,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 12),
              revenueOverviewAsync.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: AppLoaderCircular(),
                  ),
                ),
                error: (_, _) => const SizedBox.shrink(),
                data: (overview) =>
                    _buildRevenueOverviewCards(overview, cs, context),
              ),
              const SizedBox(height: 24),
              AnimatedFadeIn(
                delay: const Duration(milliseconds: 200),
                child: Text(
                  l10n.commissionRules,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 12),
              commissionAsync.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: AppLoaderCircular(),
                  ),
                ),
                error: (e, _) => PremiumCard(
                  child: PremiumEmptyState(
                    art: GenieKind.error,
                    icon: Icons.error_outline_rounded,
                    title: l10n.error,
                    message: l10n.errorLoadingMetrics,
                    actionLabel: l10n.retry,
                    onAction: () => ref.invalidate(commissionSummaryProvider),
                  ),
                ),
                data: (summary) =>
                    _buildCommissionSection(summary, cs, context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAdjustWalletDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context);
    final idController = TextEditingController();
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var submitting = false;
    var resultMsg = '';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(l10n.adjustWallet),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: idController,
                    decoration: InputDecoration(labelText: l10n.accountId),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? l10n.accountIdRequired
                        : null,
                  ),
                  TextFormField(
                    controller: amountController,
                    decoration: InputDecoration(
                      labelText: l10n.amount,
                      helperText: l10n.signedAmountHint,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    validator: (v) {
                      final n = double.tryParse(v ?? '');
                      if (n == null || n == 0) return l10n.enterValidAmount;
                      return null;
                    },
                  ),
                  TextFormField(
                    controller: noteController,
                    decoration: InputDecoration(labelText: l10n.note),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? l10n.noteRequired
                        : null,
                  ),
                  if (resultMsg.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        resultMsg,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setState(() => submitting = true);
                      try {
                        final res = await ref
                            .read(adminFinancialRepositoryProvider)
                            .walletAdjust(
                              accountId: idController.text.trim(),
                              amount: double.parse(
                                amountController.text.trim(),
                              ),
                              note: noteController.text.trim(),
                            );
                        if ((res['ok'] as bool? ?? false) == true) {
                          final balance = '${res['balance_after'] ?? ''}';
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showTrackedSnackBar(
                              SnackBar(
                                content: Text(
                                  l10n.adjustWalletSuccess(balance),
                                ),
                              ),
                            );
                          }
                        } else {
                          setState(() {
                            submitting = false;
                            resultMsg = l10n.adjustWalletFailed(
                              (res['code'] as String?) ?? l10n.error,
                            );
                          });
                        }
                      } catch (e) {
                        setState(() {
                          submitting = false;
                          resultMsg = appErrorText(context, e);
                        });
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.confirm),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDirectTopupDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final l10n = AppLocalizations.of(context);
    var accountType = 'delivery';
    final idController = TextEditingController();
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    var submitting = false;
    var resultMsg = '';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(l10n.topUpAccount),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: accountType,
                    decoration: InputDecoration(labelText: l10n.accountType),
                    items: [
                      DropdownMenuItem(
                        value: 'delivery',
                        child: Text(l10n.delivery),
                      ),
                      DropdownMenuItem(
                        value: 'provider',
                        child: Text(l10n.provider),
                      ),
                    ],
                    onChanged: (v) => accountType = v ?? 'delivery',
                  ),
                  TextFormField(
                    controller: idController,
                    decoration: InputDecoration(labelText: l10n.accountId),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? l10n.accountIdRequired
                        : null,
                  ),
                  TextFormField(
                    controller: amountController,
                    decoration: InputDecoration(labelText: l10n.amount),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (v) {
                      final n = double.tryParse(v ?? '');
                      if (n == null || n <= 0) return l10n.enterValidAmount;
                      return null;
                    },
                  ),
                  TextFormField(
                    controller: noteController,
                    decoration: InputDecoration(labelText: l10n.note),
                  ),
                  if (resultMsg.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        resultMsg,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setState(() => submitting = true);
                      try {
                        final res = await ref
                            .read(adminFinancialRepositoryProvider)
                            .adminDirectTopup(
                              accountType: accountType,
                              accountId: idController.text.trim(),
                              amount: double.parse(
                                amountController.text.trim(),
                              ),
                              note: noteController.text.trim().isEmpty
                                  ? null
                                  : noteController.text.trim(),
                            );
                        if ((res['ok'] as bool? ?? false) == true) {
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showTrackedSnackBar(
                              SnackBar(content: Text(l10n.directTopupSuccess)),
                            );
                          }
                        } else {
                          setState(() {
                            submitting = false;
                            resultMsg = l10n.directTopupFailed(
                              (res['code'] as String?) ?? l10n.error,
                            );
                          });
                        }
                      } catch (e) {
                        setState(() {
                          submitting = false;
                          resultMsg = appErrorText(context, e);
                        });
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.confirm),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRevenueHero(
    RevenueOverview revenue,
    ColorScheme cs,
    BuildContext context,
  ) {
    final l10n = AppLocalizations.of(context);
    return PremiumCard(
      padding: const EdgeInsets.all(16),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            colors: [Color(0xFF5B3DF0), Color(0xFF8B5CF6)],
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
          ),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(
              Icons.account_balance_wallet_rounded,
              color: cs.onPrimary,
              size: 40,
            ),
            const SizedBox(height: 12),
            Text(
              '${l10n.currencySymbol} ${revenue.totalGmv.toStringAsFixed(2)}',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: cs.onPrimary, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.kpiTotalGmv,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: cs.onPrimary.withValues(alpha: 0.7)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRevenueOverviewCards(
    RevenueOverview overview,
    ColorScheme cs,
    BuildContext context,
  ) {
    final l10n = AppLocalizations.of(context);
    final items = [
      _MetricData(l10n.kpiTotalGmv, overview.totalGmv, const Color(0xFF5B3DF0)),
      _MetricData(
        l10n.kpiPlatformCommission,
        overview.totalCommission,
        const Color(0xFF34C759),
      ),
      _MetricData(
        l10n.returnsLabel,
        overview.refundCount.toDouble(),
        const Color(0xFFFF3B30),
      ),
      _MetricData(
        l10n.commissionRate3,
        overview.commission3pct,
        const Color(0xFFFF9500),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth > 600 ? 5 : 2;
        return GridView.count(
          crossAxisCount: crossAxisCount,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.6,
          children: items
              .map(
                (item) => PremiumCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: item.color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.account_balance_wallet_rounded,
                          color: item.color,
                          size: 16,
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${l10n.currencySymbol} ${item.value.toStringAsFixed(0)}',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.label,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: cs.onSurfaceVariant),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildCommissionSection(
    CommissionSummary summary,
    ColorScheme cs,
    BuildContext context,
  ) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        PremiumCard(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              _CommissionStatCard(
                label: l10n.total,
                value: summary.totalCommission,
                color: const Color(0xFF5B3DF0),
                context: context,
              ),
              const SizedBox(width: 12),
              _CommissionStatCard(
                label: l10n.pending,
                value: summary.pendingCommission,
                color: const Color(0xFFFF9500),
                context: context,
              ),
              const SizedBox(width: 12),
              _CommissionStatCard(
                label: l10n.realizedStat,
                value: summary.fulfilledCommission,
                color: const Color(0xFF34C759),
                context: context,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (summary.activeRules.isNotEmpty) ...[
          AnimatedFadeIn(
            delay: const Duration(milliseconds: 250),
            child: PremiumCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.activeRulesCount(summary.activeRules.length),
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ...summary.activeRules
                      .take(10)
                      .map(
                        (rule) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: rule.rate > 0
                                      ? const Color(0xFF5B3DF0)
                                            .withValues(alpha: 0.1)
                                      : cs.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusFull,
                                  ),
                                ),
                                child: Text(
                                  '${rule.rate.toStringAsFixed(0)}%',
                                  style: TextStyle(
                                    color: rule.rate > 0
                                        ? const Color(0xFF5B3DF0)
                                        : cs.onSurfaceVariant,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${rule.entityKey} (${rule.entityType})',
                                  style: Theme.of(context).textTheme.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _MetricData {
  const _MetricData(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color color;
}

class _CommissionStatCard extends StatelessWidget {
  const _CommissionStatCard({
    required this.label,
    required this.value,
    required this.color,
    required this.context,
  });

  final String label;
  final double value;
  final Color color;
  final BuildContext context;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${l10n.currencySymbol} ${value.toStringAsFixed(0)}',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold, color: color),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _FinanceQuickAction extends StatelessWidget {
  const _FinanceQuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsetsDirectional.only(end: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
