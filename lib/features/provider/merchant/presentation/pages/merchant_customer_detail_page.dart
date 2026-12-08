import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/features/provider/merchant/data/pos_customers_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pos_customer_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// One customer's account: the balance the server computes, then the ledger
/// rows that produced it.
///
/// The balance at the top is the server's number, not the sum of the rows
/// below it. The list is capped at the newest 200 rows, so adding them up here
/// would quietly disagree with the header on a long-running account.
class MerchantCustomerDetailPage extends ConsumerStatefulWidget {
  const MerchantCustomerDetailPage({
    super.key,
    required this.customerId,
    this.initial,
  });

  final String customerId;
  final PosCustomer? initial;

  @override
  ConsumerState<MerchantCustomerDetailPage> createState() =>
      _MerchantCustomerDetailPageState();
}

class _MerchantCustomerDetailPageState
    extends ConsumerState<MerchantCustomerDetailPage> {
  List<PosDebtEntry> _entries = const [];
  // What the list screen handed over is first paint only. The balance shown is
  // re-read from pos_customers_list on every load, so a payment taken on another
  // device moves it here too.
  PosCustomer? _customer;
  bool _loading = true;
  Object? _error;

  PosCustomersApi get _api => ref.read(posCustomersApiProvider);

  @override
  void initState() {
    super.initState();
    _customer = widget.initial;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final merchantId = await ref.read(providerMerchantIdProvider.future);
      if (merchantId.isEmpty) throw const PosCustomerException('NO_MERCHANT');
      final rows = await _api.ledger(
        merchantId: merchantId,
        customerId: widget.customerId,
      );
      // The server's balance, not a figure derived from the ledger below it: the
      // list is capped at the newest 200 rows, and a balance summed from a capped
      // list would quietly disagree with the shop's own total.
      final customers = await _api.list(merchantId);
      PosCustomer? fresh;
      for (final c in customers) {
        if (c.id == widget.customerId) {
          fresh = c;
          break;
        }
      }
      if (mounted) {
        setState(() {
          _entries = rows;
          if (fresh != null) _customer = fresh;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_customer?.name ?? widget.initial?.name ?? l10n.customer),
      ),
      // ErrorState is not a scrollable, so it sits outside the pull-to-refresh.
      body: _error != null
          ? ErrorState(
              message: posCustomerErrorText(l10n, _error!),
              onRetry: _load,
              retryLabel: l10n.retry,
            )
          : RefreshIndicator(onRefresh: _load, child: _body(l10n)),
    );
  }

  Widget _body(AppLocalizations l10n) {
    final customer = _customer;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.d16),
      children: [
        if (customer != null)
          _BalanceCard(customer: customer)
        else if (_loading)
          const Center(child: CircularProgressIndicator()),
        const SizedBox(height: AppSpacing.d16),
        Text(
          l10n.posDebtLedgerTitle,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: AppSpacing.d8),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.d24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_entries.isEmpty)
          AppEmptyState(
            icon: Icons.receipt_long_rounded,
            title: l10n.posDebtLedgerTitle,
            message: l10n.posDebtEmpty,
          )
        else
          ..._entries.map((e) => _LedgerTile(entry: e)),
      ],
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.customer});

  final PosCustomer customer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.d16),
      decoration: BoxDecoration(
        color: AppColors.brandPurple.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppSpacing.d16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((customer.phone ?? '').isNotEmpty)
            Text(
              customer.phone!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: AppSpacing.d8),
          Text(l10n.posCustomerTotalOutstanding),
          Text(
            '${formatMoney(customer.balance)} ${l10n.egp}',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: customer.owes ? theme.colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _LedgerTile extends StatelessWidget {
  const _LedgerTile({required this.entry});

  final PosDebtEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final sign = entry.isCharge ? '+' : '-';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(switch (entry.kind) {
        'charge' => Icons.shopping_bag_outlined,
        'payment' => Icons.payments_outlined,
        _ => Icons.undo_rounded,
      }),
      title: Text(posDebtKindLabel(l10n, entry.kind)),
      subtitle: Text(
        [
          DateFormat('yyyy-MM-dd HH:mm').format(entry.createdAt),
          if ((entry.note ?? '').isNotEmpty) entry.note!,
        ].join('  ·  '),
        style: theme.textTheme.bodySmall,
      ),
      trailing: Text(
        '$sign${formatMoney(entry.amount)} ${l10n.egp}',
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: entry.isCharge ? theme.colorScheme.error : null,
        ),
      ),
    );
  }
}
