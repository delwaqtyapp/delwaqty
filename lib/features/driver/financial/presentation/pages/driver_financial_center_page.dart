import 'package:delwaqty/features/insurance/presentation/widgets/insurance_entry_tile.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/provider/financial/presentation/providers/financial_providers.dart';
import 'package:delwaqty/features/driver/financial/presentation/providers/driver_financial_providers.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';

// Localized labels: raw backend codes never show in Arabic.
String _localizedTxType(AppLocalizations l10n, String type) => switch (type) {
  'credit' => l10n.walletTxCredit,
  'debit' => l10n.walletTxDebit,
  _ => type,
};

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

/// The signed-out state of a money screen: the sentence alone was a dead end -
/// a captain whose session expired mid-shift was told to sign in and given no
/// way to do it. Same shape as WalletTransactionsPage, and push (not go) so
/// back returns to where they were.
class _SignedOutGate extends StatelessWidget {
  const _SignedOutGate({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AppEmptyState(
        art: GenieKind.loginRequired,
        icon: Icons.lock_outline_rounded,
        title: l10n.loginRequired,
        message: l10n.pleaseLogInFinances,
        actionLabel: l10n.login,
        onAction: () => context.push('/login'),
      ),
    );
  }
}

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
        body: _SignedOutGate(l10n: l10n),
      );
    }
    final profileAsync = ref.watch(driverProfileProvider(userId));
    final driverId = profileAsync.asData?.value?.id;
    if (driverId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.financialCenter)),
        body: profileAsync.isLoading
            ? const Center(child: CircularProgressIndicator())
            : profileAsync.hasError
            ? AppEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline_rounded,
                title: l10n.error,
                message: appErrorText(context, profileAsync.error!),
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(driverProfileProvider(userId)),
              )
            : _SignedOutGate(l10n: l10n),
      );
    }

    final summary = ref.watch(financialSummaryProvider);
    final grace = ref.watch(graceProvider);
    final topups = ref.watch(topupRequestsProvider);
    final wallet = ref.watch(driverWalletDetailProvider(driverId));
    final earningsSummary = ref.watch(driverEarningsSummaryProvider(driverId));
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
            const InsuranceEntryTile(
              captain: true,
              route: '/driver/financial-center/insurance',
            ),
            summary.when(
              data: (s) => Column(
                children: [
                  _StatCard(
                    title: l10n.walletBalance,
                    value: '${s.balance.toStringAsFixed(2)} $symbol',
                  ),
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
                // trip-only; the total card (trip + bonus +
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
            const SizedBox(height: 12),
            Text(
              l10n.recentTransactions,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            summary.when(
              data: (s) => s.recentTransactions.isEmpty
                  ? Text(l10n.noTransactionsYet)
                  : Column(
                      children: s.recentTransactions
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
                                    Text(t.description),
                                    Text(
                                      _localizedTxType(l10n, t.type),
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
                                        t.amount.toStringAsFixed(2),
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
