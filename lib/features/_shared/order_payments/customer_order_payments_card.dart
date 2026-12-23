import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/inline_retry_notice.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/_shared/order_payments/order_payments_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/core/utils/money_parse.dart';

String _money(AppLocalizations l10n, Object? v) {
  final n = (v as num?)?.toDouble() ?? 0;
  return l10n.amountWithCurrency(formatMoney(n), l10n.currencySymbol);
}

/// Parses a typed order-payment amount with the shared money rules in
/// money_parse.dart (Arabic-Indic digits, thousands groups, a decimal
/// comma). Zero stays zero: a deposit or a direct fee of zero is a real
/// answer its callers judge, not a missing amount.
double? parseOrderAmount(String raw) => parseMoneyAmount(raw, allowZero: true);

String statusLabel(AppLocalizations l10n, String? s) => switch (s) {
  'confirmed' => l10n.opStatusConfirmed,
  'rejected' => l10n.opStatusRejected,
  _ => l10n.opStatusPending,
};

Color statusColor(BuildContext context, String? s) => switch (s) {
  'confirmed' => const Color(0xFF2E7D32),
  'rejected' => Theme.of(context).colorScheme.error,
  _ => Theme.of(context).colorScheme.tertiary,
};

/// Customer view on the order page: what is due, what is paid, and a way to
/// report a transfer to the merchant's account.
class CustomerOrderPaymentsCard extends ConsumerWidget {
  const CustomerOrderPaymentsCard({
    super.key,
    required this.orderId,
    required this.merchantId,
    this.closed = false,
  });

  final String orderId;
  final String merchantId;
  final bool closed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final summary = ref.watch(orderPaymentSummaryProvider(orderId));
    final payments = ref.watch(orderPaymentsListProvider(orderId));
    return summary.when(
      loading: () => const SizedBox.shrink(),
      // A payments section that vanishes says nothing at all: the customer
      // cannot tell a slow load from a broken one, and on this card silence
      // can hide a deposit he still owes.
      error: (error, _) => InlineRetryNotice(
        message: appErrorMessage(l10n, error),
        onRetry: () {
          ref.invalidate(orderPaymentSummaryProvider(orderId));
          ref.invalidate(orderPaymentsListProvider(orderId));
        },
      ),
      data: (s) {
        final dep = (s['deposit_required'] as num?)?.toDouble();
        final pending = (s['pending'] as num?)?.toDouble() ?? 0;
        final outstanding = (s['outstanding'] as num?)?.toDouble() ?? 0;
        final rows = payments.value ?? const <Map<String, dynamic>>[];
        final depositLeft = dep == null
            ? 0.0
            : (dep -
                  rows
                      .where(
                        (p) =>
                            p['kind'] == 'deposit' && p['status'] != 'rejected',
                      )
                      .fold<double>(
                        0,
                        (a, p) => a + ((p['amount'] as num?)?.toDouble() ?? 0),
                      ));
        // Existing order pages stay unchanged until a deposit is set or a
        // payment was reported.
        if (dep == null && rows.isEmpty) return const SizedBox.shrink();
        final canPayDeposit = !closed && dep != null && depositLeft > 0.009;
        final canPayRest = !closed && outstanding - pending > 0.009;
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.opTitle,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _line(theme, l10n.opOrderTotal, _money(l10n, s['total'])),
                  _line(
                    theme,
                    l10n.opDeposit,
                    dep == null ? l10n.opDepositNone : _money(l10n, dep),
                  ),
                  _line(theme, l10n.opPaid, _money(l10n, s['paid'])),
                  if (pending > 0)
                    _line(theme, l10n.opPendingConfirm, _money(l10n, pending)),
                  _line(
                    theme,
                    l10n.opRemaining,
                    _money(l10n, outstanding),
                    bold: true,
                  ),
                  for (final p in rows) ...[
                    const Divider(height: 20),
                    Row(
                      children: [
                        Expanded(child: Text(_money(l10n, p['amount']))),
                        Text(
                          statusLabel(l10n, p['status'] as String?),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: statusColor(context, p['status'] as String?),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if ((p['status'] == 'rejected') &&
                        ((p['rejection_reason'] ?? '') as String).isNotEmpty)
                      Text(
                        p['rejection_reason'] as String,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                  if (canPayDeposit || canPayRest) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => _openPaySheet(
                          context,
                          ref,
                          kind: canPayDeposit ? 'deposit' : 'balance',
                          amount: canPayDeposit
                              ? depositLeft
                              : outstanding - pending,
                        ),
                        child: Text(
                          canPayDeposit
                              ? l10n.opPayDeposit
                              : l10n.opPayRemaining,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _line(ThemeData theme, String k, String v, {bool bold = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(k, style: theme.textTheme.bodyMedium)),
            Text(
              v,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: bold ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      );

  Future<void> _openPaySheet(
    BuildContext context,
    WidgetRef ref, {
    required String kind,
    required double amount,
  }) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PaySheet(
        orderId: orderId,
        merchantId: merchantId,
        kind: kind,
        amount: amount,
      ),
    );
    if (done == true) {
      ref.invalidate(orderPaymentSummaryProvider(orderId));
      ref.invalidate(orderPaymentsListProvider(orderId));
    }
  }
}

class _PaySheet extends ConsumerStatefulWidget {
  const _PaySheet({
    required this.orderId,
    required this.merchantId,
    required this.kind,
    required this.amount,
  });

  final String orderId;
  final String merchantId;
  final String kind;
  final double amount;

  @override
  ConsumerState<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends ConsumerState<_PaySheet> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.amount == widget.amount.roundToDouble()
        ? formatMoney(widget.amount)
        : widget.amount.toStringAsFixed(2),
  );
  final _reference = TextEditingController();
  String? _accountId;
  XFile? _proof;
  Uint8List? _proofBytes;
  bool _busy = false;
  late final String _key =
      'op_${widget.orderId}_${DateTime.now().microsecondsSinceEpoch}';

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final p = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (p == null) return;
    final b = await p.readAsBytes();
    if (!mounted) return;
    setState(() {
      _proof = p;
      _proofBytes = b;
    });
  }

  Future<void> _submit(String method, Map<String, dynamic> sel) async {
    final l10n = AppLocalizations.of(context);
    final amount = parseOrderAmount(_amount.text);
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.enterValidAmount)));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(orderPaymentsRepositoryProvider)
          .submit(
            orderId: widget.orderId,
            kind: widget.kind,
            amount: amount,
            method: method,
            reference: _reference.text,
            proofBytes: _proofBytes,
            proofName: _proof?.name,
            accountId: sel['id'] as String?,
            idempotencyKey: _key,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.opSubmitted)));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  String _chipLabel(
    AppLocalizations l10n,
    Map<String, dynamic> a,
    List<Map<String, dynamic>> all,
  ) {
    final base = _methodName(l10n, a['method'] as String);
    final dup = all.where((x) => x['method'] == a['method']).length > 1;
    if (!dup) return base;
    final digits = ((a['account_number'] ?? '') as String).trim();
    final tail = digits.length > 4
        ? digits.substring(digits.length - 4)
        : digits;
    return tail.isEmpty ? base : '$base ...$tail';
  }

  String _methodName(AppLocalizations l10n, String m) => switch (m) {
    'instapay' => l10n.paymentInstapay,
    'vodafone_cash' => l10n.paymentVodafoneCash,
    'bank_transfer' => l10n.paymentBankTransfer,
    _ => m,
  };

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
        child: accounts.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text(appErrorText(context, e)),
          data: (list) {
            final active = list.where((a) => a['is_active'] == true).toList();
            if (active.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.opTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(l10n.opNoMerchantAccount),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(l10n.close),
                      ),
                    ),
                  ],
                ),
              );
            }
            final sel = active.firstWhere(
              (a) => a['id'] == _accountId,
              orElse: () => active.first,
            );
            final method = sel['method'] as String;
            final number = ((sel['account_number'] ?? '') as String).trim();
            final name = ((sel['account_name'] ?? '') as String).trim();
            final instr = ((sel['instructions'] ?? '') as String).trim();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.kind == 'deposit'
                      ? l10n.opPayDeposit
                      : l10n.opPayRemaining,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final a in active)
                      ChoiceChip(
                        label: Text(_chipLabel(l10n, a, active)),
                        selected: a['id'] == sel['id'],
                        onSelected: (_) =>
                            setState(() => _accountId = a['id'] as String?),
                      ),
                  ],
                ),
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withValues(
                      alpha: 0.18,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.4,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.opSendTo,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (name.isNotEmpty)
                        Text(
                          name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      if (number.isNotEmpty)
                        Row(
                          children: [
                            Expanded(
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: SelectableText(
                                  number,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.copyAccountNumber,
                              icon: const Icon(Icons.copy_rounded, size: 20),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: number));
                                ScaffoldMessenger.of(context)
                                    .showTrackedSnackBar(
                                      SnackBar(
                                        content: Text(l10n.copyAccountNumber),
                                      ),
                                    );
                              },
                            ),
                          ],
                        ),
                      if (instr.isNotEmpty)
                        Text(instr, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: l10n.opAmountSent,
                    prefixText: '${l10n.currencySymbol} ',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _reference,
                  maxLength: 120,
                  decoration: InputDecoration(
                    labelText: l10n.transferReference,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.attach_file_rounded),
                  title: Text(l10n.proofOfPayment),
                  subtitle: Text(
                    _proof == null ? l10n.tapToAddProof : _proof!.name,
                  ),
                  trailing: _proof == null
                      ? null
                      : TextButton(
                          onPressed: _pick,
                          child: Text(l10n.changeProof),
                        ),
                  onTap: _proof == null ? _pick : null,
                ),
                Text(
                  l10n.opProofVisible,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : () => _submit(method, sel),
                    child: _busy
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.opSubmit),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
