import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_order_card.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/order_transfer_flow.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/_shared/order_payments/customer_order_payments_card.dart'
    show parseOrderAmount, statusColor, statusLabel;
import 'package:delwaqty/features/_shared/order_payments/order_payments_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Future<void> showMerchantOrderPaymentsSheet(
  BuildContext context, {
  required String orderId,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.75,
    maxChildSize: 0.95,
    builder: (ctx, scroll) => OrderTransferFlow(
      orderId: orderId,
      actor: DirectActor.merchant,
      legacy: MerchantOrderPaymentsSheet(orderId: orderId, controller: scroll),
    ),
  ),
);

String _errText(BuildContext context, Object e) =>
    e.toString().contains('FORBIDDEN')
    ? AppLocalizations.of(context).opOwnerOnly
    : appErrorText(context, e);

String _money(AppLocalizations l10n, Object? v) {
  final n = (v as num?)?.toDouble() ?? 0;
  final s = n == n.roundToDouble()
      ? n.toStringAsFixed(0)
      : n.toStringAsFixed(2);
  return l10n.amountWithCurrency(s, l10n.currencySymbol);
}

class MerchantOrderPaymentsSheet extends ConsumerStatefulWidget {
  const MerchantOrderPaymentsSheet({
    super.key,
    required this.orderId,
    required this.controller,
  });

  final String orderId;
  final ScrollController controller;

  @override
  ConsumerState<MerchantOrderPaymentsSheet> createState() =>
      _MerchantOrderPaymentsSheetState();
}

class _MerchantOrderPaymentsSheetState
    extends ConsumerState<MerchantOrderPaymentsSheet> {
  final _depositAmount = TextEditingController();
  bool _byPercent = true;
  double _percent = 30;
  bool _busy = false;

  @override
  void dispose() {
    _depositAmount.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(orderPaymentSummaryProvider(widget.orderId));
    ref.invalidate(orderPaymentsListProvider(widget.orderId));
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<void> Function() job, String okMessage) async {
    setState(() => _busy = true);
    try {
      await job();
      if (!mounted) return;
      _toast(okMessage);
      _refresh();
    } catch (e) {
      if (mounted) _toast(_errText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveDeposit() async {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(orderPaymentsRepositoryProvider);
    if (_byPercent) {
      await _run(
        () => repo.setDeposit(widget.orderId, percent: _percent),
        l10n.opDepositSaved,
      );
    } else {
      final a = parseOrderAmount(_depositAmount.text);
      if (a == null || a < 0) {
        _toast(l10n.enterValidAmount);
        return;
      }
      await _run(
        () => repo.setDeposit(widget.orderId, amount: a),
        l10n.opDepositSaved,
      );
    }
  }

  Future<void> _decide(Map<String, dynamic> p, bool confirm) async {
    final l10n = AppLocalizations.of(context);
    String? reason;
    if (!confirm) {
      final c = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.opReject),
          content: TextField(
            controller: c,
            maxLength: 300,
            decoration: InputDecoration(labelText: l10n.opRejectReason),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.opReject),
            ),
          ],
        ),
      );
      reason = c.text;
      c.dispose();
      if (ok != true) return;
    }
    await _run(
      () => ref
          .read(orderPaymentsRepositoryProvider)
          .decide(p['id'] as String, confirm: confirm, reason: reason),
      confirm ? l10n.opStatusConfirmed : l10n.opStatusRejected,
    );
  }

  Future<void> _viewProof(String path) async {
    try {
      final url = await ref
          .read(orderPaymentsRepositoryProvider)
          .proofUrl(path);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) _toast(_errText(context, e));
    }
  }

  Future<void> _editAccounts() async {
    final repo = ref.read(orderPaymentsRepositoryProvider);
    final merchantId = await repo.merchantIdOfOrder(widget.orderId);
    if (merchantId == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AccountsSheet(merchantId: merchantId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final summary = ref.watch(orderPaymentSummaryProvider(widget.orderId));
    final payments = ref.watch(orderPaymentsListProvider(widget.orderId));
    return ListView(
      controller: widget.controller,
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      children: [
        Text(
          l10n.opTitle,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        summary.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text(_errText(context, e)),
          data: (s) => Column(
            children: [
              _row(theme, l10n.opOrderTotal, _money(l10n, s['total'])),
              _row(
                theme,
                l10n.opDeposit,
                s['deposit_required'] == null
                    ? l10n.opDepositNone
                    : _money(l10n, s['deposit_required']),
              ),
              _row(theme, l10n.opPaid, _money(l10n, s['paid'])),
              _row(theme, l10n.opPendingConfirm, _money(l10n, s['pending'])),
              _row(
                theme,
                l10n.opRemaining,
                _money(l10n, s['outstanding']),
                bold: true,
              ),
            ],
          ),
        ),
        const Divider(height: 28),
        Text(
          l10n.opSetDeposit,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text(l10n.opPercent),
              selected: _byPercent,
              onSelected: (_) => setState(() => _byPercent = true),
            ),
            ChoiceChip(
              label: Text(l10n.opFixedAmount),
              selected: !_byPercent,
              onSelected: (_) => setState(() => _byPercent = false),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_byPercent)
          Wrap(
            spacing: 8,
            children: [
              for (final p in const [20.0, 30.0, 50.0, 100.0])
                ChoiceChip(
                  label: Text('${p.toStringAsFixed(0)}%'),
                  selected: _percent == p,
                  onSelected: (_) => setState(() => _percent = p),
                ),
            ],
          )
        else
          TextField(
            controller: _depositAmount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              prefixText: '${l10n.currencySymbol} ',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton(
            onPressed: _busy ? null : _saveDeposit,
            child: Text(l10n.save),
          ),
        ),
        const Divider(height: 28),
        payments.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) => Text(_errText(context, e)),
          data: (rows) {
            if (rows.isEmpty) {
              return Text(
                l10n.opNoPayments,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            }
            return Column(
              children: [
                for (final p in rows)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _money(l10n, p['amount']),
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Text(
                                statusLabel(l10n, p['status'] as String?),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: statusColor(
                                    context,
                                    p['status'] as String?,
                                  ),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          if (((p['transfer_reference'] ?? '') as String)
                              .isNotEmpty)
                            Text(
                              '${l10n.transferReference}: ${p['transfer_reference']}',
                              style: theme.textTheme.bodySmall,
                            ),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (p['proof_path'] != null)
                                TextButton(
                                  onPressed: () =>
                                      _viewProof(p['proof_path'] as String),
                                  child: Text(l10n.opViewProof),
                                ),
                              if (p['status'] == 'pending') ...[
                                FilledButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _decide(p, true),
                                  child: Text(l10n.opConfirmReceived),
                                ),
                                OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _decide(p, false),
                                  child: Text(l10n.opReject),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.account_balance_wallet_outlined),
          label: Text(l10n.opMyAccounts),
          onPressed: _editAccounts,
        ),
      ],
    );
  }

  Widget _row(ThemeData theme, String k, String v, {bool bold = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(k)),
            Text(
              v,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: bold ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      );
}

class _AccountsSheet extends ConsumerStatefulWidget {
  const _AccountsSheet({required this.merchantId});

  final String merchantId;

  @override
  ConsumerState<_AccountsSheet> createState() => _AccountsSheetState();
}

class _AccountsSheetState extends ConsumerState<_AccountsSheet> {
  String _method = 'instapay';
  final _name = TextEditingController();
  final _number = TextEditingController();
  final _instr = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    _instr.dispose();
    super.dispose();
  }

  String _methodName(AppLocalizations l10n, String m) => switch (m) {
    'instapay' => l10n.paymentInstapay,
    'vodafone_cash' => l10n.paymentVodafoneCash,
    'bank_transfer' => l10n.paymentBankTransfer,
    _ => m,
  };

  Future<void> _add() async {
    final l10n = AppLocalizations.of(context);
    if (_number.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(orderPaymentsRepositoryProvider)
          .saveAccount(
            merchantId: widget.merchantId,
            method: _method,
            displayName: _methodName(l10n, _method),
            accountName: _name.text,
            accountNumber: _number.text,
            instructions: _instr.text,
          );
      _name.clear();
      _number.clear();
      _instr.clear();
      ref.invalidate(merchantPaymentAccountsProvider(widget.merchantId));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showTrackedSnackBar(SnackBar(content: Text(l10n.opAccountSaved)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showTrackedSnackBar(SnackBar(content: Text(_errText(context, e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> a) async {
    try {
      await ref
          .read(orderPaymentsRepositoryProvider)
          .saveAccount(
            merchantId: widget.merchantId,
            method: a['method'] as String,
            displayName: a['display_name'] as String,
            accountName: a['account_name'] as String?,
            accountNumber: a['account_number'] as String?,
            instructions: a['instructions'] as String?,
            isActive: !(a['is_active'] as bool),
            id: a['id'] as String,
          );
      ref.invalidate(merchantPaymentAccountsProvider(widget.merchantId));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showTrackedSnackBar(SnackBar(content: Text(_errText(context, e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final accounts = ref.watch(
      merchantPaymentAccountsProvider(widget.merchantId),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.opMyAccounts,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            accounts.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text(_errText(context, e)),
              data: (list) => list.isEmpty
                  ? Text(l10n.opNoAccounts)
                  : Column(
                      children: [
                        for (final a in list)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${a['display_name']}  ${a['account_number'] ?? ''}',
                            ),
                            subtitle: Text((a['account_name'] ?? '') as String),
                            value: a['is_active'] as bool,
                            onChanged: (_) => _toggle(a),
                          ),
                      ],
                    ),
            ),
            const Divider(height: 24),
            Wrap(
              spacing: 8,
              children: [
                for (final m in const ['instapay', 'vodafone_cash'])
                  ChoiceChip(
                    label: Text(_methodName(l10n, m)),
                    selected: _method == m,
                    onSelected: (_) => setState(() => _method = m),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: l10n.accountNameLabel),
            ),
            TextField(
              controller: _number,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: l10n.accountNumberLabel),
            ),
            TextField(
              controller: _instr,
              decoration: InputDecoration(labelText: l10n.instructionsLabel),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _add,
                child: Text(l10n.opAddAccount),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
