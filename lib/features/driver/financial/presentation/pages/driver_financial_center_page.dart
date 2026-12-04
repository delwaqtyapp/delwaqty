import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/provider/financial/presentation/providers/financial_providers.dart';
import 'package:delwaqty/features/driver/financial/presentation/providers/driver_financial_providers.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/driver_stats.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';

// Localized labels: raw backend codes never show in Arabic.
String _localizedTopupStatus(AppLocalizations l10n, String status) =>
    switch (status) {
      'pending' => l10n.pending,
      'approved' => l10n.approved,
      'rejected' => l10n.rejected,
      _ => status,
    };

String _localizedMethod(AppLocalizations l10n, String method) =>
    switch (method) {
      'bank_transfer' => l10n.bankTransfer,
      'wallet' => l10n.wallet,
      'cash' => l10n.cash,
      _ => method,
    };

String _localizedCurrency(AppLocalizations l10n, String currency) =>
    currency == 'EGP' ? l10n.egp : currency;

class DriverFinancialCenterPage extends ConsumerWidget {
  const DriverFinancialCenterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final userId = authState is AuthAuthenticated ? authState.user.id : null;
    if (userId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.financialCenter)),
        body: Center(child: Text(l10n.pleaseLogInFinances)),
      );
    }
    final profileAsync = ref.watch(driverProfileProvider(userId));
    final driverId = profileAsync.asData?.value?.id;
    if (driverId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.financialCenter)),
        body: profileAsync.isLoading
            ? const Center(child: CircularProgressIndicator())
            : Center(child: Text(l10n.pleaseLogInFinances)),
      );
    }

    final summary = ref.watch(financialSummaryProvider);
    final grace = ref.watch(graceProvider);
    final topups = ref.watch(topupRequestsProvider);
    final wallet = ref.watch(driverWalletDetailProvider(driverId));
    final earningsSummary = ref.watch(driverEarningsSummaryProvider(driverId));
    final ledger = ref.watch(driverEarningsProvider(driverId));
    final obligations = ref.watch(driverObligationsSummaryProvider(driverId));
    final symbol = l10n.currencySymbol;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.financialCenter)),
      // Docked bottom bar: a floating pill overlaid metric cards at
      // mid-scroll. It sits above the shell's floating nav (96) and
      // never covers list content.
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 104),
        child: FilledButton.icon(
          onPressed: () => context.push('/driver/financial-center/topup'),
          icon: const Icon(Icons.add),
          label: Text(l10n.topUp),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(financialSummaryProvider);
          ref.invalidate(graceProvider);
          ref.invalidate(topupRequestsProvider);
          ref.invalidate(driverWalletDetailProvider(driverId));
          ref.invalidate(driverEarningsProvider(driverId));
          ref.invalidate(driverEarningsSummaryProvider(driverId));
          ref.invalidate(driverObligationsSummaryProvider(driverId));
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            // Clear the docked top-up bar and the shell's floating
            // nav so the last rows are never hidden underneath them.
            16 +
                96 +
                kFloatingNavClearance +
                MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            summary.when(
              data: (s) => Column(
                children: [
                  _StatCard(
                    title: l10n.commissionRate,
                    value: '${s.commissionRate.toStringAsFixed(2)}%',
                  ),
                  _StatCard(
                    title: l10n.pendingTopups,
                    value: '${s.pendingTopups}',
                  ),
                ],
              ),
              loading: () =>
                  const Center(child: GenieLoader(kind: GenieKind.loaderBox)),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(appErrorText(context, e)),
              ),
            ),
            wallet.when(
              data: (w) => Column(
                children: [
                  // 718: the headline balance is the driver_earnings ledger
                  // (get_driver_wallet_detail), not wallets.balance. Trip
                  // credits never write wallets — only request_withdrawal
                  // debits counters — so get_my_financial_summary reported
                  // 0.00 while the dashboard and the earnings RPCs (same
                  // ledger) reported 27.90. get_my_financial_summary
                  // itself is untouched (607 pins it); the agreement is
                  // Dart-only — see ADR-150.
                  _StatCard(
                    title: l10n.walletBalance,
                    value: '${w.balance.toStringAsFixed(2)} $symbol',
                  ),
                  _StatCard(
                    title: l10n.availableBalance,
                    value:
                        '${(w.balance - w.pendingWithdrawals).clamp(0.0, double.infinity).toStringAsFixed(2)} $symbol',
                  ),
                  _StatCard(
                    title: l10n.pendingWithdrawals,
                    value: '${w.pendingWithdrawals.toStringAsFixed(2)} $symbol',
                  ),
                  _StatCard(
                    title: l10n.totalWithdrawn,
                    value: '${w.totalWithdrawn.toStringAsFixed(2)} $symbol',
                  ),
                ],
              ),
              loading: () => const SizedBox.shrink(),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(appErrorText(context, e)),
              ),
            ),
            grace.when(
              data: (g) => _StatCard(
                title: l10n.graceLabel,
                value: l10n.graceUsed(g.limit, g.remaining, g.used),
              ),
              loading: () => const SizedBox.shrink(),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(appErrorText(context, e)),
              ),
            ),
            earningsSummary.when(
              data: (s) {
                // Server-side totals over ALL rows (migration 617): trip
                // rows are stored net of commission, so the trip sum is
                // already the driver's net for trips — but it is NOT the
                // driver's net overall. The card is therefore labelled
                // trip-only; the total card (trip + bonus + tips +
                // adjustments) is the honest net figure, and the
                // adjustments card appears whenever a correction exists so
                // a driver with a correction sees it. Never sum the
                // paginated list — it is capped at 30 rows across all types.
                return Column(
                  children: [
                    _StatCard(
                      title: l10n.driverTripNetEarnings,
                      value: '${s.tripNet.toStringAsFixed(2)} $symbol',
                    ),
                    if (s.adjustments != 0)
                      _StatCard(
                        title: l10n.driverEarningsAdjustments,
                        value: '${s.adjustments.toStringAsFixed(2)} $symbol',
                      ),
                    _StatCard(
                      title: l10n.driverTotalEarnings,
                      value: '${s.total.toStringAsFixed(2)} $symbol',
                    ),
                  ],
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(appErrorText(context, e)),
              ),
            ),
            obligations.when(
              data: (o) {
                if (o.openCount == 0) return const SizedBox.shrink();
                return _DebtCard(
                  summary: o,
                  symbol: symbol,
                  onConfirm: (obligation) async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (_) => _ConfirmSettlementDialog(
                        obligation: obligation,
                        symbol: symbol,
                      ),
                    );
                    if (confirmed == true) {
                      ref.invalidate(
                        driverObligationsSummaryProvider(driverId),
                      );
                    }
                  },
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(appErrorText(context, e)),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.recentTransactions,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            // 718: recent transactions are the driver_earnings ledger rows
            // (getEarnings), the same source the dashboard and the earnings
            // log read — not the wallets list from get_my_financial_summary,
            // which never sees trip credits. Amounts are signed: credits
            // positive, withdrawals negative.
            ledger.when(
              data: (rows) => rows.isEmpty
                  ? Text(l10n.noTransactionsYet)
                  : Column(
                      children: rows
                          .map(
                            (e) => Card(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_ledgerTypeLabel(l10n, e.type)),
                                    Text(
                                      _shortDate(e.createdAt),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                    const SizedBox(height: 4),
                                    // The amount sits on its own line so
                                    // it never squeezes the description.
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: Text(
                                        '${e.amount >= 0 ? '+' : ''}${e.amount.toStringAsFixed(2)} $symbol',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
              loading: () => const SizedBox.shrink(),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(appErrorText(context, e)),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.topUpHistory,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            topups.when(
              data: (list) => list.isEmpty
                  ? Text(l10n.noTopUpRequests)
                  : Column(
                      children: list
                          .map(
                            (t) => Card(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${t.amount.toStringAsFixed(2)} ${_localizedCurrency(l10n, t.currency)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      '${_localizedTopupStatus(l10n, t.status)} · ${_localizedMethod(l10n, t.paymentMethod)}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                    // The rejection reason takes the full
                                    // width below; an unbounded trailing
                                    // Text crashed the tile layout.
                                    if (t.rejectionReason != null &&
                                        t.rejectionReason!.isNotEmpty)
                                      Text(
                                        t.rejectionReason!,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error,
                                            ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
              loading: () =>
                  const Center(child: GenieLoader(kind: GenieKind.loaderBox)),
              error: (e, _) => Text(appErrorText(context, e)),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.title, required this.value});
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(title: Text(title), subtitle: Text(value)),
  );
}

// Ledger row types (migration 718): the same labels the earnings log uses.
// Raw backend codes never show in Arabic.
String _ledgerTypeLabel(AppLocalizations l10n, String type) => switch (type) {
  'trip' => l10n.trip,
  'bonus' => l10n.bonus,
  'tip' => l10n.tip,
  'incentive' => l10n.incentiveBalance,
  'withdrawal' => l10n.withdrawalType,
  _ => l10n.adjustment,
};

String _obligationKindLabel(AppLocalizations l10n, String kind) =>
    switch (kind) {
      'goods' => l10n.obligationGoods,
      'commission' => l10n.obligationCommission,
      'reversal' => l10n.obligationReversal,
      // kinds are CHECK-constrained to the three above; unreachable.
      _ => l10n.adjustment,
    };

String _shortDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 718: what the captain owes, with the earliest due date and one row per
/// open obligation. Platform-owed rows can be closed here with the code the
/// admin issued; merchant-owed rows are closed by the merchant
/// (merchant_confirm_obligation_paid), so they carry no button.
class _DebtCard extends StatelessWidget {
  const _DebtCard({
    required this.summary,
    required this.symbol,
    required this.onConfirm,
  });

  final DriverObligationsSummary summary;
  final String symbol;
  final void Function(DriverObligationEntry obligation) onConfirm;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.amountYouOwe,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${summary.openTotal.toStringAsFixed(2)} $symbol',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (summary.earliestDueAt != null) ...[
              const SizedBox(height: 4),
              Text(
                '${l10n.directDueDate}: ${_shortDate(summary.earliestDueAt!)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            ...summary.obligations.map(
              (o) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(_obligationKindLabel(l10n, o.kind)),
                        ),
                        Text(
                          '${o.kind == 'reversal' ? '-' : ''}${o.amount.toStringAsFixed(2)} $symbol',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    Text(
                      '${o.owedTo == 'merchant' ? l10n.owedToMerchant : l10n.owedToPlatform} · ${l10n.directDueDate} ${_shortDate(o.dueAt)}',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (o.owedTo == 'platform' && o.kind != 'reversal')
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          onPressed: () => onConfirm(o),
                          child: Text(l10n.confirmSettlement),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 718: the captain closes one platform-owed debt with the 4-digit code the
/// admin issued. A wrong code is told plainly (INVALID_CODE); five wrong
/// codes lock the obligation for 10 minutes (570, LOCKED) — both need their
/// own sentence instead of the generic error, or the captain retries blind
/// into the lockout.
class _ConfirmSettlementDialog extends ConsumerStatefulWidget {
  const _ConfirmSettlementDialog({
    required this.obligation,
    required this.symbol,
  });

  final DriverObligationEntry obligation;
  final String symbol;

  @override
  ConsumerState<_ConfirmSettlementDialog> createState() =>
      _ConfirmSettlementDialogState();
}

class _ConfirmSettlementDialogState
    extends ConsumerState<_ConfirmSettlementDialog> {
  final _codeController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(dispatchRepositoryProvider)
          .confirmSettlement(widget.obligation.id, code);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final text = e.toString();
      setState(() {
        _busy = false;
        _error = text.contains('INVALID_CODE')
            ? l10n.settlementWrongCode
            : text.contains('LOCKED')
                ? l10n.settlementLocked
                : appErrorText(context, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.confirmSettlement),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_obligationKindLabel(l10n, widget.obligation.kind)} · ${widget.obligation.amount.toStringAsFixed(2)} ${widget.symbol}',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _codeController,
            decoration: InputDecoration(
              labelText: l10n.settlementCode,
              hintText: l10n.enterSettlementCode,
            ),
            keyboardType: TextInputType.number,
            enabled: !_busy,
            onSubmitted: (_) => _confirm(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _confirm,
          child: Text(l10n.confirmSettlement),
        ),
      ],
    );
  }
}
