import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart'
    show myAdminPermissionsProvider;
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_finance_sections.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_home_hero.dart'
    show adminPendingTopupCountProvider;

class AdminFinancialCenter extends ConsumerWidget {
  const AdminFinancialCenter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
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
          ref.invalidate(adminPendingTopupCountProvider);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                  data: (revenue) => FinanceHero(revenue: revenue),
                ),
              ),
              const SizedBox(height: 24),
              FinanceSectionTitle(l10n.revenueSummary),
              revenueOverviewAsync.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: AppLoaderCircular(),
                  ),
                ),
                error: (_, _) => PremiumCard(
                  child: PremiumEmptyState(
                    art: GenieKind.error,
                    icon: Icons.error_outline_rounded,
                    title: l10n.error,
                    message: l10n.errorLoadingMetrics,
                    actionLabel: l10n.retry,
                    onAction: () => ref.invalidate(revenueOverviewProvider),
                  ),
                ),
                data: (overview) {
                  final cs = commissionAsync.value;
                  String fromCommission(double? v) =>
                      v == null ? '\u2014' : financeMoney(l10n, v);
                  return FinanceKpiGrid(
                    items: [
                      FinanceKpi(
                        l10n.realizedStat,
                        fromCommission(cs?.fulfilledCommission),
                        Icons.verified_rounded,
                        AppColors.successLight,
                      ),
                      FinanceKpi(
                        l10n.pending,
                        fromCommission(cs?.pendingCommission),
                        Icons.hourglass_bottom_rounded,
                        AppColors.brandBlue,
                      ),
                      FinanceKpi(
                        l10n.financeMerchantCommission,
                        financeMoney(l10n, overview.commission3pct),
                        Icons.storefront_rounded,
                        AppColors.warningLight,
                      ),
                      FinanceKpi(
                        l10n.returnsLabel,
                        '${overview.refundCount}',
                        Icons.currency_exchange_rounded,
                        AppColors.errorLight,
                      ),
                    ],
                  );
                },
              ),
              if (commissionAsync.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () =>
                          ref.invalidate(commissionSummaryProvider),
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(
                        '${l10n.errorLoadingMetrics} \u00B7 ${l10n.retry}',
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              FinanceSectionTitle(l10n.adminFinanceTools),
              FinanceToolsGrid(
                tools: [
                  FinanceTool(
                    icon: Icons.account_balance_rounded,
                    label: l10n.settlements,
                    color: AppColors.errorLight,
                    onTap: () => context.push('/admin/settlements'),
                  ),
                  FinanceTool(
                    icon: Icons.wallet_rounded,
                    label: l10n.receivingAccounts,
                    color: AppColors.warningLight,
                    onTap: () => context.push('/admin/receiving-wallets'),
                  ),
                  FinanceTool(
                    icon: Icons.swap_horiz_rounded,
                    label: l10n.pendingTopups,
                    color: AppColors.successLight,
                    badge: ref.watch(adminPendingTopupCountProvider).value ?? 0,
                    onTap: () => context.push('/admin/topup-requests'),
                  ),
                  FinanceTool(
                    icon: Icons.add_card_rounded,
                    label: l10n.topUpAccount,
                    color: AppColors.successLight,
                    onTap: () => _showDirectTopupDialog(context, ref),
                  ),
                  if (ref.watch(adminIsOwnerProvider).value ?? false)
                    FinanceTool(
                      icon: Icons.tune_rounded,
                      label: l10n.adjustWallet,
                      color: AppColors.brandViolet,
                      onTap: () => _showAdjustWalletDialog(context, ref),
                    ),
                  if (ref.watch(adminIsOwnerProvider).value ?? false)
                    FinanceTool(
                      icon: Icons.price_check_rounded,
                      label: l10n.commissionTopupsTitle,
                      color: AppColors.brandTeal,
                      onTap: () => context.push('/admin/commission-topups'),
                    ),
                  FinanceTool(
                    icon: Icons.shield_outlined,
                    label: l10n.insInsurance,
                    color: AppColors.brandTeal,
                    onTap: () => context.push('/admin/insurance'),
                  ),
                  if (ref.watch(adminIsOwnerProvider).value ?? false)
                    FinanceTool(
                      icon: Icons.toggle_on_outlined,
                      label: l10n.pswitchPlatformSwitches,
                      color: AppColors.brandViolet,
                      onTap: () => context.push('/admin/platform-switches'),
                    ),
                  FinanceTool(
                    icon: Icons.menu_book_rounded,
                    label: l10n.adminTransactionLedger,
                    color: AppColors.warningLight,
                    onTap: () => context.push('/admin/transaction-ledger'),
                  ),
                  FinanceTool(
                    icon: Icons.currency_exchange_rounded,
                    label: l10n.adminRefundRequests,
                    color: AppColors.warningLight,
                    onTap: () => context.push('/admin/refund-requests'),
                  ),
                  // 1022: merchant payout approval is owner only, so the tile
                  // is the owner's alone. It used to show for any admin holding
                  // FINANCIAL_SETTLEMENT_APPROVE, which the server no longer
                  // accepts as sufficient.
                  if (ref.watch(adminIsOwnerProvider).value ?? false)
                    FinanceTool(
                      icon: Icons.payments_rounded,
                      label: l10n.adminPayoutRequests,
                      color: AppColors.successLight,
                      onTap: () => context.push('/admin/payout-requests'),
                    ),
                  // 1022: the captain withdrawal queue needs the same
                  // permission its RPCs require (605, 601), so its tile follows
                  // the payout tile's old rule.
                  if ((ref.watch(adminIsOwnerProvider).value ?? false) ||
                      (ref
                              .watch(myAdminPermissionsProvider)
                              .value
                              ?.contains('FINANCIAL_SETTLEMENT_APPROVE') ??
                          false))
                    FinanceTool(
                      icon: Icons.call_made_rounded,
                      label: l10n.pendingWithdrawals,
                      color: AppColors.brandBlue,
                      onTap: () => context.push('/admin/withdrawal-requests'),
                    ),
                  FinanceTool(
                    icon: Icons.receipt_long_rounded,
                    label: l10n.regionalCollections,
                    color: AppColors.brandTeal,
                    onTap: () => context.push('/admin/collections'),
                  ),
                  FinanceTool(
                    icon: Icons.percent_rounded,
                    label: l10n.adminCommissions,
                    color: AppColors.brandPurple,
                    onTap: () => context.push('/admin/commissions'),
                  ),
                  FinanceTool(
                    icon: Icons.account_balance_wallet_rounded,
                    label: l10n.adminWalletIntelligence,
                    color: AppColors.brandViolet,
                    onTap: () => context.push('/admin/wallet-intelligence'),
                  ),
                  FinanceTool(
                    icon: Icons.shield_rounded,
                    label: l10n.graceManagement,
                    color: AppColors.brandPurple,
                    onTap: () => context.push('/admin/grace-management'),
                  ),
                  if (ref.watch(adminIsOwnerProvider).value ?? false)
                    FinanceTool(
                      icon: Icons.public_rounded,
                      label: l10n.globalFinancialAudit,
                      color: AppColors.brandPurple,
                      onTap: () => context.push('/admin/owner-dashboard'),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              FinanceSectionTitle(l10n.commissionRules),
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
                data: (summary) => FinanceRulesCard(summary: summary),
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
    // F28: the holder looked up for the typed account id. Confirm is
    // blocked until this is set, and it clears whenever the id changes.
    Map<String, dynamic>? holder;
    var lookingUp = false;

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
                    onChanged: (_) {
                      if (holder != null) setState(() => holder = null);
                    },
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      icon: lookingUp
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.search, size: 18),
                      label: Text(l10n.search),
                      onPressed: lookingUp
                          ? null
                          : () async {
                              final id = idController.text.trim();
                              if (id.isEmpty) return;
                              setState(() {
                                lookingUp = true;
                                resultMsg = '';
                              });
                              try {
                                final res = await ref
                                    .read(adminFinancialRepositoryProvider)
                                    .lookupWalletHolder(id);
                                if (!ctx.mounted) return;
                                setState(() {
                                  lookingUp = false;
                                  if ((res['ok'] as bool? ?? false) == true) {
                                    holder = res;
                                  } else {
                                    resultMsg = _walletLookupError(
                                      l10n,
                                      res['code'] as String?,
                                    );
                                  }
                                });
                              } catch (e) {
                                if (!ctx.mounted) return;
                                setState(() {
                                  lookingUp = false;
                                  resultMsg = appErrorText(context, e);
                                });
                              }
                            },
                    ),
                  ),
                  if (holder == null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        l10n.adminWalletLookupFirst,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (holder != null) _walletHolderCard(ctx, l10n, holder!),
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
                      // F28: no holder, no transfer -- and the second
                      // confirmation restates holder + amount + the
                      // balance the transfer leaves behind.
                      if (holder == null) {
                        setState(() => resultMsg = l10n.adminWalletLookupFirst);
                        return;
                      }
                      final amount = double.parse(amountController.text.trim());
                      final currentBalance =
                          (holder!['balance'] as num?)?.toDouble() ?? 0;
                      // The server does NOT floor debits at zero:
                      // wallet_adjust rejects a debit that would take the
                      // balance below zero (INSUFFICIENT_BALANCE, no
                      // write). Say so before the confirm dialog instead
                      // of showing a new balance that can never happen.
                      if (currentBalance + amount < 0) {
                        setState(
                          () => resultMsg = l10n.adminWalletInsufficientBalance,
                        );
                        return;
                      }
                      final confirmed = await _confirmWalletTransfer(
                        ctx,
                        l10n,
                        holderName:
                            '${holder!['full_name'] ?? holder!['email'] ?? ''}',
                        amountText: financeMoney(l10n, amount),
                        newBalanceText: financeMoney(
                          l10n,
                          currentBalance + amount,
                        ),
                      );
                      if (!confirmed || !ctx.mounted) return;
                      setState(() => submitting = true);
                      try {
                        final res = await ref
                            .read(adminFinancialRepositoryProvider)
                            .walletAdjust(
                              accountId: idController.text.trim(),
                              amount: amount,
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
                            final code = res['code'] as String?;
                            resultMsg = code == 'INSUFFICIENT_BALANCE'
                                ? l10n.adminWalletInsufficientBalance
                                : l10n.adjustWalletFailed(code ?? l10n.error);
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
    // F28: see _showAdjustWalletDialog -- same holder-lookup gate.
    Map<String, dynamic>? holder;
    var lookingUp = false;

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
                        child: Text(l10n.providerAdminLabel),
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
                    onChanged: (_) {
                      if (holder != null) setState(() => holder = null);
                    },
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      icon: lookingUp
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.search, size: 18),
                      label: Text(l10n.search),
                      onPressed: lookingUp
                          ? null
                          : () async {
                              final id = idController.text.trim();
                              if (id.isEmpty) return;
                              setState(() {
                                lookingUp = true;
                                resultMsg = '';
                              });
                              try {
                                final res = await ref
                                    .read(adminFinancialRepositoryProvider)
                                    .lookupWalletHolder(id);
                                if (!ctx.mounted) return;
                                setState(() {
                                  lookingUp = false;
                                  if ((res['ok'] as bool? ?? false) == true) {
                                    holder = res;
                                  } else {
                                    resultMsg = _walletLookupError(
                                      l10n,
                                      res['code'] as String?,
                                    );
                                  }
                                });
                              } catch (e) {
                                if (!ctx.mounted) return;
                                setState(() {
                                  lookingUp = false;
                                  resultMsg = appErrorText(context, e);
                                });
                              }
                            },
                    ),
                  ),
                  if (holder == null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        l10n.adminWalletLookupFirst,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (holder != null) _walletHolderCard(ctx, l10n, holder!),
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
                      // F28: same holder gate + second confirmation as
                      // the adjust dialog.
                      if (holder == null) {
                        setState(() => resultMsg = l10n.adminWalletLookupFirst);
                        return;
                      }
                      final amount = double.parse(amountController.text.trim());
                      final currentBalance =
                          (holder!['balance'] as num?)?.toDouble() ?? 0;
                      final confirmed = await _confirmWalletTransfer(
                        ctx,
                        l10n,
                        holderName:
                            '${holder!['full_name'] ?? holder!['email'] ?? ''}',
                        amountText: financeMoney(l10n, amount),
                        newBalanceText: financeMoney(
                          l10n,
                          currentBalance + amount,
                        ),
                      );
                      if (!confirmed || !ctx.mounted) return;
                      setState(() => submitting = true);
                      try {
                        final res = await ref
                            .read(adminFinancialRepositoryProvider)
                            .adminDirectTopup(
                              accountType: accountType,
                              accountId: idController.text.trim(),
                              amount: amount,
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
                            final code = res['code'] as String?;
                            resultMsg = code == 'INSUFFICIENT_BALANCE'
                                ? l10n.adminWalletInsufficientBalance
                                : l10n.directTopupFailed(code ?? l10n.error);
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
}

/// F28: the holder card for the wallet adjust / direct top-up dialogs --
/// who the typed account id belongs to, and what is in the wallet now.
Widget _walletHolderCard(
  BuildContext context,
  AppLocalizations l10n,
  Map<String, dynamic> holder,
) {
  final balance = (holder['balance'] as num?)?.toDouble() ?? 0;
  return Card(
    margin: const EdgeInsets.only(top: 12),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _holderRow(context, l10n.fullName, '${holder['full_name'] ?? ''}'),
          _holderRow(
            context,
            l10n.adminMgmtEmail,
            '${holder['email'] ?? ''}',
            ltr: true,
          ),
          _holderRow(
            context,
            l10n.phone,
            '${holder['phone'] ?? ''}',
            ltr: true,
          ),
          _holderRow(context, l10n.balance, financeMoney(l10n, balance)),
          _holderRow(context, l10n.adminRole, '${holder['role'] ?? ''}'),
        ],
      ),
    ),
  );
}

Widget _holderRow(
  BuildContext context,
  String label,
  String value, {
  bool ltr = false,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 3),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      // Email and phone are always left-to-right text, even in Arabic.
      if (ltr)
        SizedBox(
          width: double.infinity,
          child: Text(
            value,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.left,
          ),
        )
      else
        Text(value),
    ],
  ),
);

/// F28: server lookup codes are not user-facing; map the known ones to
/// localized strings. Anything unknown falls back to the generic error.
String _walletLookupError(AppLocalizations l10n, String? code) {
  return switch (code) {
    'FORBIDDEN_OWNER_ONLY' => l10n.adminWalletLookupForbidden,
    'ACCOUNT_NOT_FOUND' => l10n.adminWalletAccountNotFound,
    _ => l10n.error,
  };
}

/// F28: the second confirmation. Restates the holder, the signed
/// amount and the balance the transfer leaves behind, so a mistyped
/// account id or amount gets one more chance to be caught.
Future<bool> _confirmWalletTransfer(
  BuildContext context,
  AppLocalizations l10n, {
  required String holderName,
  required String amountText,
  required String newBalanceText,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.adminWalletConfirmTitle),
      content: Text(
        l10n.adminWalletConfirmBody(amountText, holderName, newBalanceText),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l10n.confirm),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
