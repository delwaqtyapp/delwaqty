import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

String _money(AppLocalizations l10n, num v) =>
    l10n.insMoneyEgp((v.toStringAsFixed(2)).toString());

String _date(Object? iso) {
  final d = DateTime.tryParse(iso as String? ?? '')?.toLocal();
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

String _ledgerKind(AppLocalizations l10n, String k) => switch (k) {
  'topup' => l10n.insTopUp,
  'withdraw' => l10n.insWithdrawal,
  'reserve' => l10n.insHeldForAnOrder,
  'release' => l10n.insHoldReleased,
  'guarantee_payout' => l10n.insGuaranteePaidToTheMerchant,
  'refund_payout' => l10n.insRefundToACustomer,
  _ => l10n.insSettlement,
};

/// What a ledger row is called.
///
/// A `refund_payout` debit leaves the merchant's insurance before the customer is
/// paid: 977 records what is owed as a pending obligation and 1003 records the cash
/// handover. "Refund to a customer" reads as done, so the row says which of the two
/// it is - owed or paid - from the `payment_state` the server sends. When the server
/// does not send one (an older build of it) or the obligation was withdrawn, the
/// neutral label stays: it is the only one that does not assert a payment.
String insuranceLedgerTitle(AppLocalizations l10n, Map<String, dynamic> row) {
  final kind = (row['kind'] as String?) ?? '';
  if (kind != 'refund_payout') return _ledgerKind(l10n, kind);
  return switch (row['payment_state']) {
    'owed' => l10n.insRefundOwed,
    'paid' => l10n.insRefundPaid,
    _ => l10n.insRefundToACustomer,
  };
}

String _status(AppLocalizations l10n, String s) => switch (s) {
  'pending' => l10n.insUnderReview,
  'approved' => l10n.insApproved,
  'rejected' => l10n.insRejected,
  'paid' => l10n.insTransferred,
  'postponed' => l10n.insPostponed,
  _ => s,
};

/// The insurance wallet: one view for both sides (captain and merchant).
/// Everything the numbers say comes from the server overview.
///
/// While the platform switch is off and the holder still has a balance, it
/// shows only the balance, the history and the settlement request: nothing
/// that adds money.
class InsuranceWalletView extends ConsumerStatefulWidget {
  const InsuranceWalletView({super.key, required this.captain});

  /// true for the captain wallet, false for the merchant wallet.
  final bool captain;

  @override
  ConsumerState<InsuranceWalletView> createState() =>
      _InsuranceWalletViewState();
}

class _InsuranceWalletViewState extends ConsumerState<InsuranceWalletView> {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  XFile? _proof;
  bool _busy = false;
  List<Map<String, dynamic>> _accounts = const [];
  bool _amountSeeded = false;

  FutureProvider<InsuranceOverview> get _provider => widget.captain
      ? driverInsuranceOverviewProvider
      : merchantInsuranceOverviewProvider;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    try {
      final a = await ref.read(insuranceApiProvider).receivingAccounts();
      if (mounted) setState(() => _accounts = a);
    } catch (_) {}
  }

  num? _parse(String raw) {
    final b = StringBuffer();
    for (final r in raw.trim().runes) {
      if (r >= 0x660 && r <= 0x669) {
        b.write(r - 0x660);
      } else if (r >= 0x6F0 && r <= 0x6F9) {
        b.write(r - 0x6F0);
      } else if (r == 0x66B || r == 0x2C || r == 0x60C) {
        b.write('.');
      } else {
        b.writeCharCode(r);
      }
    }
    final t = b.toString();
    if (!RegExp(r'^\d{1,7}(\.\d{1,2})?$').hasMatch(t)) return null;
    final v = num.parse(t);
    return v > 0 ? v : null;
  }

  Future<void> _pickProof() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked != null && mounted) setState(() => _proof = picked);
  }

  Future<void> _refresh() async {
    ref.invalidate(_provider);
    await ref.read(_provider.future);
  }

  Future<void> _topup() async {
    final amount = _parse(_amount.text);
    if (amount == null) {
      context.showAppSnackBar(
        AppLocalizations.of(context).insEnterAValidAmount,
        isError: true,
      );
      return;
    }
    final proof = _proof;
    if (proof == null) {
      context.showAppSnackBar(
        AppLocalizations.of(context).insAttachTheTransferImageFirst,
        isError: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final name = proof.name;
      final dot = name.lastIndexOf('.');
      await ref
          .read(insuranceApiProvider)
          .requestTopup(
            captain: widget.captain,
            amount: amount,
            proofBytes: await proof.readAsBytes(),
            proofExtension: dot >= 0
                ? name.substring(dot + 1).toLowerCase()
                : 'jpg',
            reference: _reference.text.trim(),
          );
      _amount.clear();
      _reference.clear();
      setState(() => _proof = null);
      if (mounted) {
        context.showAppSnackBar(
          AppLocalizations.of(context).insTheTopUpRequestWas,
        );
      }
      await _refresh();
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(
          insuranceErrorText(AppLocalizations.of(context), e),
          isError: true,
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Two confirmations before the request is sent (the owner's rule for any
  /// money leaving the wallet): the account number, then the amount.
  Future<void> _settle(InsuranceOverview o) async {
    final account = TextEditingController();
    var when = 'now';
    DateTime? picked;
    final at = await showDialog<DateTime>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(AppLocalizations.of(context).insSettlementRequestTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppLocalizations.of(context).insAmountLine(
                  (_money(
                    AppLocalizations.of(context),
                    widget.captain ? o.available : o.balance,
                  )).toString(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: account,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context)
                      .insAccountNumberForTheTransfer,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: when,
                onChanged: (v) async {
                  if (v == 'date') {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: DateTime.now().add(const Duration(days: 2)),
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 60)),
                    );
                    if (d == null) return;
                    picked = DateTime(d.year, d.month, d.day, 12);
                  }
                  setLocal(() => when = v ?? 'now');
                },
                child: Column(
                  children: [
                    RadioListTile<String>(
                      value: 'now',
                      title: Text(AppLocalizations.of(context).insNow),
                    ),
                    RadioListTile<String>(
                      value: 'tomorrow',
                      title: Text(AppLocalizations.of(context).insTomorrow),
                    ),
                    RadioListTile<String>(
                      value: 'date',
                      title: Text(AppLocalizations.of(context).insAnotherDay),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(AppLocalizations.of(context).insCancel),
            ),
            FilledButton(
              onPressed: () {
                if (account.text.trim().length < 5) return;
                final now = DateTime.now();
                Navigator.of(ctx).pop(switch (when) {
                  'tomorrow' => now.add(const Duration(days: 1)),
                  'date' => picked ?? now.add(const Duration(days: 2)),
                  _ => now.add(const Duration(minutes: 1)),
                });
              },
              child: Text(AppLocalizations.of(context).insContinue),
            ),
          ],
        ),
      ),
    );
    final number = account.text.trim();
    account.dispose();
    if (at == null || !mounted) return;
    final first = await _confirm(
      AppLocalizations.of(context).insConfirmTheNumber,
      AppLocalizations.of(context).insTheMoneyWillBeSent((number).toString()),
    );
    if (!first || !mounted) return;
    final second = await _confirm(
      AppLocalizations.of(context).insFinalConfirmation,
      AppLocalizations.of(context).insYouAreAskingToSettle(
        (_money(
          AppLocalizations.of(context),
          widget.captain ? o.available : o.balance,
        )).toString(),
      ),
    );
    if (!second || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(insuranceApiProvider)
          .requestSettlement(at: at, account: number);
      if (mounted) {
        context.showAppSnackBar(
          AppLocalizations.of(context).insTheSettlementRequestWasSent,
        );
      }
      await _refresh();
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(
          insuranceErrorText(AppLocalizations.of(context), e),
          isError: true,
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(AppLocalizations.of(context).insNo),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(AppLocalizations.of(context).insYes),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _editNumber(Map<String, dynamic> s) async {
    final c = TextEditingController(
      text: s['payout_account_number'] as String? ?? '',
    );
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context).insEditAccountNumber),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppLocalizations.of(context).insCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(c.text.trim()),
            child: Text(AppLocalizations.of(context).insSave),
          ),
        ],
      ),
    );
    c.dispose();
    if (v == null || v.length < 5 || !mounted) return;
    try {
      await ref
          .read(insuranceApiProvider)
          .editSettlementNumber(s['id'] as String, v);
      if (mounted)
        context.showAppSnackBar(
          AppLocalizations.of(context).insTheNumberWasUpdated,
        );
      await _refresh();
    } catch (e) {
      if (mounted)
        context.showAppSnackBar(
          insuranceErrorText(AppLocalizations.of(context), e),
          isError: true,
        );
    }
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_provider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(insuranceErrorText(AppLocalizations.of(context), e)),
            TextButton(
              onPressed: () => ref.invalidate(_provider),
              child: Text(AppLocalizations.of(context).insTryAgain),
            ),
          ],
        ),
      ),
      data: (o) {
        if (!o.visible) {
          return Center(
            child: Text(
              AppLocalizations.of(context).insThisServiceIsNotAvailable,
            ),
          );
        }
        if (!_amountSeeded && o.enabled) {
          _amountSeeded = true;
          final seed = widget.captain
              ? (o.minimum - o.balance).clamp(0, double.infinity)
              : (o.suggested ?? o.minimum);
          if (seed > 0) _amount.text = seed.toStringAsFixed(0);
        }
        final pending = o.settlements.where((s) => s['status'] == 'pending');
        final canSettle =
            pending.isEmpty && (widget.captain ? o.available : o.balance) > 0;
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!o.enabled)
                Card(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(AppLocalizations.of(context).insStoppedBanner),
                  ),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(AppLocalizations.of(context).insInsuranceBalance),
                      Text(
                        _money(AppLocalizations.of(context), o.balance),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      if (widget.captain) ...[
                        const SizedBox(height: 8),
                        Text(
                          AppLocalizations.of(context).insHeldForActiveOrders(
                            (_money(
                              AppLocalizations.of(context),
                              o.reserved ?? 0,
                            )).toString(),
                          ),
                        ),
                        Text(
                          AppLocalizations.of(context).insFreeForNewOrders(
                            (_money(
                              AppLocalizations.of(context),
                              o.available,
                            )).toString(),
                          ),
                        ),
                      ],
                      if (o.enabled) ...[
                        const SizedBox(height: 8),
                        Text(
                          AppLocalizations.of(context).insMinimum(
                            (_money(
                              AppLocalizations.of(context),
                              o.minimum,
                            )).toString(),
                          ),
                        ),
                        if (o.belowMinimum)
                          Text(
                            widget.captain
                                ? AppLocalizations.of(context)
                                      .insBelowMinimumCaptain
                                : AppLocalizations.of(context)
                                      .insBelowMinimumMerchant,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                      if (o.withdrawalSuspended)
                        Text(
                          AppLocalizations.of(context)
                              .insAfterTheLastSettlementThe,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (o.enabled)
                _section(AppLocalizations.of(context).insTopUpInsurance, [
                  if (_accounts.isNotEmpty)
                    for (final a in _accounts)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          (a['method'] == 'instapay')
                              ? AppLocalizations.of(context).insInstapay
                              : AppLocalizations.of(context).insVodafoneCash,
                        ),
                        subtitle: SelectableText(
                          a['account_identifier'] as String? ?? '',
                        ),
                      ),
                  Text(AppLocalizations.of(context).insSendTheAmountToOne),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).insAmountEgp,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _reference,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                          .insReferenceNumberOptional,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _pickProof,
                    icon: const Icon(Icons.image_outlined),
                    label: Text(
                      _proof == null
                          ? AppLocalizations.of(context)
                                .insAddTheTransferScreenshot
                          : AppLocalizations.of(context)
                                .insScreenshotAdded((_proof!.name).toString()),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy ? null : _topup,
                    child: Text(
                      AppLocalizations.of(context).insSendTheTopUpRequest,
                    ),
                  ),
                ]),
              if (canSettle)
                _section(AppLocalizations.of(context).insWithdrawBalance, [
                  Text(
                    AppLocalizations.of(context).insYouCanRequestASettlement,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _settle(o),
                    child: Text(
                      AppLocalizations.of(context).insRequestASettlement,
                    ),
                  ),
                ]),
              for (final s in o.settlements.take(3))
                Card(
                  child: ListTile(
                    title: Text(
                      AppLocalizations.of(context).insSettlementRequestAmount(
                        (_money(
                          AppLocalizations.of(context),
                          s['amount'] as num,
                        )).toString(),
                      ),
                    ),
                    subtitle: Text(
                      '${_status(AppLocalizations.of(context), s['status'] as String)}'
                      '${s['promised_transfer_window'] != null ? '\nالتحويل: ${s['promised_transfer_window']}' : ''}'
                      '${s['postponement_reason'] != null ? '\nالسبب: ${s['postponement_reason']}' : ''}'
                      '\n${_date(s['created_at'])}',
                    ),
                    isThreeLine: true,
                    trailing:
                        s['status'] == 'pending' &&
                            (DateTime.tryParse(
                                  s['edit_deadline'] as String? ?? '',
                                )?.isAfter(DateTime.now()) ??
                                false)
                        ? TextButton(
                            onPressed: () => _editNumber(s),
                            child: Text(
                              AppLocalizations.of(context).insEditTheNumber,
                            ),
                          )
                        : null,
                  ),
                ),
              if (o.topups.isNotEmpty)
                _section(AppLocalizations.of(context).insTopUpRequests, [
                  for (final t in o.topups)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _money(
                          AppLocalizations.of(context),
                          t['amount'] as num,
                        ),
                      ),
                      subtitle: Text(
                        '${_status(AppLocalizations.of(context), t['status'] as String)} · ${_date(t['created_at'])}'
                        '${t['review_reason'] != null ? '\n${t['review_reason']}' : ''}',
                      ),
                    ),
                ]),
              if (o.withdrawals.isNotEmpty)
                _section(AppLocalizations.of(context).insTransfers, [
                  for (final w in o.withdrawals)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _money(
                          AppLocalizations.of(context),
                          w['amount'] as num,
                        ),
                      ),
                      subtitle: Text(
                        '${_status(AppLocalizations.of(context), w['status'] as String)} · ${_date(w['created_at'])}'
                        '${w['recharge_grace_ends_at'] != null ? '\nمهلة الشحن لحد ${_date(w['recharge_grace_ends_at'])}' : ''}',
                      ),
                    ),
                ]),
              if (widget.captain && o.uncovered.isNotEmpty)
                _section(
                  AppLocalizations.of(context).insOrdersDeliveredToYouWithout,
                  [
                    for (final u in o.uncovered)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          AppLocalizations.of(context).insShortBy(
                            (_money(
                              AppLocalizations.of(context),
                              u['shortfall'] as num,
                            )).toString(),
                          ),
                        ),
                        subtitle: Text(
                          AppLocalizations.of(context).insFromGoodsValue(
                            (_money(
                              AppLocalizations.of(context),
                              u['goods_value'] as num,
                            )).toString(),
                            (_date(u['created_at'])).toString(),
                          ),
                        ),
                      ),
                  ],
                ),
              _section(AppLocalizations.of(context).insActivity, [
                if (o.ledger.isEmpty)
                  Text(AppLocalizations.of(context).insNoActivityYet),
                for (final l in o.ledger)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      insuranceLedgerTitle(AppLocalizations.of(context), l),
                    ),
                    subtitle: Text(_date(l['created_at'])),
                    trailing: Text(
                      '${(l['amount'] as num) > 0 ? '+' : ''}'
                      '${(l['amount'] as num).toStringAsFixed(2)}',
                    ),
                  ),
              ]),
            ],
          ),
        );
      },
    );
  }
}
