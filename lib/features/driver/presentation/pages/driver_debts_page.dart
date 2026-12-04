import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/driver_obligation.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/receiving_account.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

final _debtsProvider =
    FutureProvider.family<
      ({List<DriverObligation> obligations, double totalOpen}),
      String
    >((ref, driverId) {
      return ref.watch(dispatchRepositoryProvider).getMyObligations();
    });

final _debtsReceivingAccountsProvider =
    FutureProvider.family<List<ReceivingAccount>, String>((
      ref,
      driverId,
    ) async {
      return ref.watch(dispatchRepositoryProvider).getReceivingAccounts();
    });

/// R4-CAP-05: the captain's own open debts with due dates, plus the numbers
/// to pay them on (677). Nothing here pays, chases or clears a debt.
class DriverDebtsPage extends ConsumerWidget {
  const DriverDebtsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final userId = authState is AuthAuthenticated ? authState.user.id : null;
    if (userId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.myDebts)),
        body: Center(child: Text(l10n.pleaseLogIn)),
      );
    }
    final profileAsync = ref.watch(driverProfileProvider(userId));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.myDebts)),
      body: profileAsync.when(
        loading: () =>
            const Center(child: GenieLoader(kind: GenieKind.loaderBox)),
        error: (e, _) => ErrorState(
          art: GenieKind.error,
          message: appErrorText(context, e),
          retryLabel: AppLocalizations.of(context).errorRetryCta,
          onRetry: () => ref.invalidate(driverProfileProvider(userId)),
        ),
        data: (profile) {
          if (profile == null) {
            return Center(child: Text(l10n.noActiveTrip));
          }
          return _DebtsBody(driverId: profile.id);
        },
      ),
    );
  }
}

class _DebtsBody extends ConsumerWidget {
  const _DebtsBody({required this.driverId});
  final String driverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final debtsAsync = ref.watch(_debtsProvider(driverId));

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(_debtsProvider(driverId));
        ref.invalidate(_debtsReceivingAccountsProvider(driverId));
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          debtsAsync.when(
            loading: () =>
                const Center(child: GenieLoader(kind: GenieKind.loaderBox)),
            error: (e, _) => ErrorState(
              art: GenieKind.error,
              message: appErrorText(context, e),
              retryLabel: AppLocalizations.of(context).errorRetryCta,
              onRetry: () => ref.invalidate(_debtsProvider(driverId)),
            ),
            data: (debts) {
              if (debts.obligations.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text(l10n.noOpenDebts)),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TotalCard(totalOpen: debts.totalOpen),
                  const SizedBox(height: 16),
                  for (final debt in debts.obligations) ...[
                    _DebtRow(debt: debt),
                    const SizedBox(height: 12),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          _DebtPaymentAccountsCard(driverId: driverId),
        ],
      ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({required this.totalOpen});
  final double totalOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.debtTotalOpen,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.amountWithCurrency(
                totalOpen.toStringAsFixed(2),
                l10n.currencySymbol,
              ),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DebtRow extends StatelessWidget {
  const _DebtRow({required this.debt});
  final DriverObligation debt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    _kindLabel(l10n, debt.kind),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.amountWithCurrency(
                    debt.amount.toStringAsFixed(2),
                    l10n.currencySymbol,
                  ),
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Flexible(
                  child: Text(
                    '${l10n.debtDueOn} ${_formatDue(debt.dueAt)}',
                    style: AppTextStyles.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (debt.isOverdue) ...[
                  const SizedBox(width: 8),
                  Text(
                    l10n.debtOverdue,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _kindLabel(AppLocalizations l10n, String kind) {
    switch (kind) {
      case 'goods':
        return l10n.debtKindGoods;
      case 'commission':
        return l10n.debtKindCommission;
      case 'reversal':
        return l10n.debtKindReversal;
      default:
        return kind;
    }
  }

  String _formatDue(DateTime d) {
    final month = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    final hour = d.hour.toString().padLeft(2, '0');
    final minute = d.minute.toString().padLeft(2, '0');
    return '${d.year}-$month-$day $hour:$minute';
  }
}

/// The payment numbers a captain settles his open debt on (677). Renders
/// nothing when the server returns no numbered accounts.
class _DebtPaymentAccountsCard extends ConsumerWidget {
  const _DebtPaymentAccountsCard({required this.driverId});
  final String driverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accountsAsync = ref.watch(_debtsReceivingAccountsProvider(driverId));
    return accountsAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (accounts) {
        if (accounts.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.debtPaymentAccounts,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.debtPaymentAccountsHint,
                  style: AppTextStyles.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final account in accounts) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          account.name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        account.identifier,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (account != accounts.last) const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
