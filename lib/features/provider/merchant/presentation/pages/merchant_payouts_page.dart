import 'package:flutter/material.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/data/merchant_payouts_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// 1023: a cap rendered the way the rest of the payout copy renders money.
///
/// Two decimals, not zero. The remaining allowance is a subtraction - the limit minus
/// what the day has used - and neither number need be whole, so rendering it to the
/// pound shows the merchant a figure he cannot withdraw. toStringAsFixed(0) also
/// rounds rather than truncating: a remainder of 1234.5 renders as "1,235", which
/// overstates the allowance, and overstating is worse than truncating. Two decimals is
/// what the ledger rows on this page already use (:206, :238, :267), so the cap line is
/// no longer the only money on the screen shown without its piastres.
String _payoutCapMoney(AppLocalizations l10n, num? value) => l10n
    .amountWithCurrency((value ?? 0).toStringAsFixed(2), l10n.currencySymbol);

String payoutErrorText(AppLocalizations l10n, Object e) =>
    switch (payoutErrorKey(e)) {
      // 1023: the caps, with the number the server refused on.
      'OVER_REQUEST_LIMIT' => l10n.payoutErrorOverRequestLimit(
        _payoutCapMoney(l10n, e is PayoutException ? e.limit : null),
      ),
      'OVER_DAILY_LIMIT' => l10n.payoutErrorOverDailyLimit(
        _payoutCapMoney(l10n, e is PayoutException ? e.limit : null),
        _payoutCapMoney(l10n, e is PayoutException ? e.remaining : null),
      ),
      'INSUFFICIENT_BALANCE' => l10n.payoutErrorBalance,
      // 1013: a zero cap names itself, so the merchant is told there is nothing
      // to withdraw rather than being shown a balance error for a number he can
      // see is not there.
      'NOTHING_AVAILABLE' => l10n.payoutErrorNothingAvailable,
      'PENDING_EXISTS' => l10n.payoutErrorPending,
      'DUES_UNKNOWN' => l10n.walletAvailableUnknown,
      'AMBIGUOUS_MERCHANT' ||
      'MULTIPLE_MERCHANTS' ||
      'NO_MERCHANT' ||
      'NOT_OWNER' => l10n.payoutErrorMerchantUnsupported,
      'INVALID_AMOUNT' => l10n.payoutErrorAmount,
      'FORBIDDEN' => l10n.payoutErrorForbidden,
      // 601 review codes: reviewing your own request is a permission
      // refusal; a missing reason is the note requirement.
      'SELF_REVIEW_NOT_ALLOWED' => l10n.payoutErrorForbidden,
      'NOTE_REQUIRED' => l10n.adminRefundNoteRequired,
      _ => l10n.payoutErrorGeneric,
    };

String payoutStatusLabel(AppLocalizations l10n, String status) =>
    switch (status) {
      'approved' => l10n.payoutStatusApproved,
      'rejected' => l10n.rejected,
      'paid' => l10n.paid,
      'reversed' => l10n.payoutStatusReversed,
      _ => l10n.pending,
    };

/// Parses a typed amount; null when it is not a positive number with at most
/// two decimals.
num? parsePayoutAmount(String text) {
  final v = num.tryParse(text.trim().replaceAll(',', '.'));
  if (v == null || v <= 0 || v.isNaN || v.isInfinite) return null;
  if ((v * 100).round() != v * 100) return null;
  return v;
}

class MerchantPayoutsPage extends StatefulWidget {
  const MerchantPayoutsPage({super.key});

  @override
  State<MerchantPayoutsPage> createState() => _MerchantPayoutsPageState();
}

class _MerchantPayoutsPageState extends State<MerchantPayoutsPage> {
  final _api = MerchantPayoutsApi();
  final _walletApi = DirectPaymentsApi();
  MerchantLedger? _ledger;
  MerchantWalletSummary? _summary;
  List<PayoutRequestRow> _requests = [];
  bool _loading = true;
  bool _busy = false;

  /// Which load is the latest. A completion older than this must not write state.
  int _loadGeneration = 0;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 1013 review: a load can start while an earlier one is still waiting on the
    // wallet summary. `mounted` says the widget is alive, not that this load is the
    // latest, so an older completion could publish its own result over a newer one -
    // an older summary that failed sets null, and the offer stays disabled until the
    // next refresh even though the newer load knew the balance. Only the newest load
    // writes state.
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // No store id: the server uses the caller's only store, or fails
      // loud with MULTIPLE_MERCHANTS (migration 617). Pre-resolving via
      // resolve_my_merchant (LIMIT 1, oldest) used to pick a store silently
      // and made MULTIPLE_MERCHANTS unreachable. A full store picker is
      // still a follow-up; until then multi-store owners see the
      // unsupported error instead of a silently wrong ledger.
      final ledger = await _api.ledger();
      final reqs = await _api.myRequests();
      // 1013: the number this page may offer is 851's `available`, the same
      // figure the wallet page shows. A failure here leaves it null, which
      // disables the button - unknown is never zero.
      MerchantWalletSummary? summary;
      try {
        summary = await _walletApi.walletSummary();
      } catch (_) {}
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _ledger = ledger;
          _summary = summary;
          _requests = reqs;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _request() async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    // One key per dialog: a retry of the same submit replays instead of
    // creating a second request.
    final key = 'app-${DateTime.now().microsecondsSinceEpoch}';
    final amount = await showDialog<num>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.payoutRequest),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: l10n.amount),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final v = parsePayoutAmount(controller.text);
              if (v == null) {
                ctx.showAppSnackBar(l10n.payoutErrorAmount, isError: true);
                return;
              }
              Navigator.of(ctx).pop(v);
            },
            child: Text(l10n.submit),
          ),
        ],
      ),
    );
    if (amount == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.requestPayout(amount, idempotencyKey: key);
      if (mounted) context.showAppSnackBar(l10n.payoutRequested);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(payoutErrorText(l10n, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final ledger = _ledger;
    final available = _summary?.available;
    // 1013: a live request is pending OR approved - an approved request still
    // holds the money until the transfer is recorded, so it blocks a second one.
    final hasPending = _requests.any(
      (r) => r.status == 'pending' || r.status == 'approved',
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.merchantPayouts),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || ledger == null
          ? AdminErrorState(
              message: _error is PayoutException
                  ? payoutErrorText(l10n, _error!)
                  : appErrorText(context, _error),
              onRetry: _load,
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (ledger.merchantName.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '${l10n.storeName}: ${ledger.merchantName}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          // 1013: the headline is the number the wallet page
                          // shows - the server's `available` - and the button is
                          // enabled on that same number. Earnings sit under it
                          // as a component of the net, not as a second pot: two
                          // screens disagreeing about what a merchant can take is
                          // the wallet disagreeing with itself.
                          Text(l10n.walletAvailable),
                          const SizedBox(height: 4),
                          Text(
                            available == null
                                ? l10n.walletAvailableUnknown
                                : available.toStringAsFixed(2),
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${l10n.earnings}: ${ledger.balance.toStringAsFixed(2)}',
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed:
                                (_busy ||
                                    hasPending ||
                                    available == null ||
                                    available <= 0)
                                ? null
                                : _request,
                            icon: const Icon(Icons.payments_rounded),
                            label: Text(l10n.payoutRequest),
                          ),
                          if (hasPending)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                l10n.payoutErrorPending,
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.payoutRequestsTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final r in _requests)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(r.amount.toStringAsFixed(2)),
                      subtitle: Text(
                        '${payoutStatusLabel(l10n, r.status)}'
                        '${(r.rejectionReason ?? '').isEmpty ? '' : ': ${r.rejectionReason}'}',
                      ),
                      trailing: Text(
                        r.createdAt.toLocal().toString().substring(0, 10),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.payoutLedgerTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (ledger.entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(l10n.payoutLedgerEmpty),
                    ),
                  for (final e in ledger.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        e.isCredit
                            ? Icons.south_west_rounded
                            : Icons.north_east_rounded,
                        color: e.isCredit ? Colors.green : cs.error,
                      ),
                      title: Text(
                        '${e.isCredit ? '+' : '-'}${e.amount.toStringAsFixed(2)}',
                      ),
                      subtitle: Text(e.description ?? ''),
                      trailing: Text(
                        e.createdAt.toLocal().toString().substring(0, 10),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
