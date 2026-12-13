import 'package:delwaqty/features/insurance/presentation/widgets/insurance_entry_tile.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/merchant/data/topup_key_store.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/core/utils/cairo_calendar.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/shared/widgets/readable_fit_text.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/supply_receipts_card.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pending_handoffs.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/remittance_extensions.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Parses a typed amount. Accepts Arabic-Indic and Persian digits and the
/// Arabic decimal separator. Returns null unless finite, positive and sane.
num? parseWalletAmount(String raw) {
  final b = StringBuffer();
  for (final r in raw.trim().runes) {
    if (r >= 0x660 && r <= 0x669) {
      b.write(r - 0x660); // Arabic-Indic digits
    } else if (r >= 0x6F0 && r <= 0x6F9) {
      b.write(r - 0x6F0); // Persian digits
    } else if (r == 0x66B || r == 0x2C || r == 0x60C) {
      b.write('.'); // Arabic decimal separator, comma, Arabic comma
    } else {
      b.writeCharCode(r);
    }
  }
  final text = b.toString();
  if (!RegExp(r'^\d{1,6}(\.\d{1,2})?$').hasMatch(text)) return null;
  final v = num.parse(text);
  return v > 0 && v.isFinite ? v : null;
}

/// The merchant's prepaid commission account: balance, lock state, history
/// and top-up requests. Money moves only through the server RPCs.
/// The row title for a receiving account.
///
/// A known method gets its own string. Anything else shows the name the platform
/// gave it, because a default arm that calls an unknown destination "Vodafone
/// Cash" is a payment instruction that is wrong, which is worse than one that is
/// merely unfamiliar. Only when the platform gave it no name does the raw method
/// show, and that is visible enough to be reported.
String platformAccountLabel(PlatformAccount a, AppLocalizations l) =>
    switch (a.method) {
      'instapay' => l.walletAccountInstapay,
      'vodafone_cash' => l.walletAccountVodafone,
      'bank_transfer' => l.bankTransfer,
      _ => a.name.isNotEmpty ? a.name : a.method,
    };

class MerchantWalletPage extends ConsumerStatefulWidget {
  const MerchantWalletPage({super.key, this.merchantId});
  final String? merchantId;
  @override
  ConsumerState<MerchantWalletPage> createState() => _MerchantWalletPageState();
}

class _MerchantWalletPageState extends ConsumerState<MerchantWalletPage> {
  MerchantWallet? _wallet;
  MerchantWalletSummary? _summary;
  List<PlatformAccount> _accounts = const [];
  List<CommissionTopup>? _commissionTopups;
  String? _topupsMerchantId;
  bool _loading = true, _busy = false;
  // 1057's receipts read, in its own state: a receipts failure must not blank
  // the wallet figures above it, and a withheld total must stay withheld.
  MerchantReceipts? _receipts;
  SupplyReceiptsRange _range = SupplyReceiptsRange.today;
  bool _receiptsLoading = false;

  /// The range [_receipts] was read for. Rows read for one range are never
  /// printed under another range's label.
  SupplyReceiptsRange? _receiptsRange;

  /// The failure of the last receipts read for [_range]. The rows stay; the card
  /// says the read failed.
  Object? _receiptsError;

  /// Bumped by every receipts read. A response from an older read is dropped
  /// whole, rows and loading flag together: a slow اليوم answer that lands after
  /// الشهر was tapped would otherwise write its rows and clear the spinner the
  /// newer read is still holding.
  int _receiptsRead = 0;
  Object? _error;
  String? _merchantId;
  final _amount = TextEditingController(), _ref = TextEditingController();
  final _handoffsKey = GlobalKey<PendingHandoffsSectionState>();

  @override
  void initState() {
    super.initState();
    tzdata.initializeTimeZones();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _merchantId =
          widget.merchantId ??
          await ref.read(providerMerchantIdProvider.future);
      if (_merchantId == null || _merchantId!.isEmpty) {
        throw const DirectPaymentException('NO_MERCHANT');
      }
      final w = await ref
          .read(directPaymentsApiProvider)
          .wallet(merchantId: _merchantId);
      // 851's read, in the same try: a wallet screen that cannot show the
      // available figure must say so, not fall back to the ledger balance.
      final s = await ref
          .read(directPaymentsApiProvider)
          .walletSummary(merchantId: _merchantId);
      var accounts = const <PlatformAccount>[];
      try {
        accounts = await ref.read(directPaymentsApiProvider).platformAccounts();
      } catch (_) {}
      List<CommissionTopup>? topups;
      try {
        topups = await ref
            .read(directPaymentsApiProvider)
            .commissionTopups(merchantId: _merchantId);
      } catch (_) {}
      if (mounted) {
        setState(() {
          _wallet = w;
          _summary = s;
          _accounts = accounts;
          _commissionTopups = topups;
          _topupsMerchantId = _merchantId;
        });
      }
      // The receipts read belongs to the same refresh: a wallet that reloads
      // while the receipts stay stale would show two different days.
      await _loadReceipts();
      // A wallet refresh refreshes the handoffs on the same page too.
      _handoffsKey.currentState?.reload();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Reads 1057 for the chosen range. The range is resolved to Cairo days here
  /// and the server does the filtering: the app never decides which day a
  /// receipt belongs to. `_cairoDay` sends the calendar fields it is given
  /// without converting them, so the caller is what makes them Cairo's.
  Future<void> _loadReceipts() async {
    final merchantId = _merchantId;
    if (merchantId == null || merchantId.isEmpty) return;
    final read = ++_receiptsRead;
    final range = _range;
    final now = cairoTime();
    final DateTime? from = switch (range) {
      SupplyReceiptsRange.today => now,
      SupplyReceiptsRange.month => cairoMonthStart(now),
      SupplyReceiptsRange.all => null,
    };
    final DateTime? to = range == SupplyReceiptsRange.all ? null : now;
    if (mounted) {
      setState(() {
        _receiptsLoading = true;
        _receiptsError = null;
      });
    }
    try {
      final r = await ref
          .read(directPaymentsApiProvider)
          .receipts(merchantId: merchantId, from: from, to: to);
      if (!mounted || read != _receiptsRead) return;
      setState(() {
        _receipts = r;
        _receiptsRange = range;
        _receiptsError = null;
      });
    } catch (e) {
      if (!mounted || read != _receiptsRead) return;
      // The rows stay as they were: an empty card would claim the shop was paid
      // nothing, and the card renders its empty state only when the server said
      // so. What changes is that the card now says the read failed, and the rows
      // it keeps are not printed under a range they do not answer.
      setState(() => _receiptsError = e);
    } finally {
      if (mounted && read == _receiptsRead) {
        setState(() => _receiptsLoading = false);
      }
    }
  }

  void _setRange(SupplyReceiptsRange range) {
    if (range == _range) return;
    setState(() => _range = range);
    _loadReceipts();
  }

  Future<void> _topup() async {
    final l = AppLocalizations.of(context);
    final amount = parseWalletAmount(_amount.text);
    if (_busy) return;
    if (amount == null) {
      context.showAppSnackBar(l.walletAmountInvalid, isError: true);
      return;
    }
    final reference = _ref.text.trim().isEmpty ? null : _ref.text.trim();
    setState(() => _busy = true);
    try {
      // The key outlives the page and the app: same amount and reference after
      // a lost response, a restart or leaving the page reuses it; a change or a
      // success gets a new one. One slot per user and shop: a changed input
      // overwrites the stored key, so only the latest unfinished request is
      // recoverable (not full deduplication).
      // Capture the initiating identity once: the whole lifecycle (key slot,
      // clearing, completion) belongs to it, even if the account changes
      // mid-request.
      final api = ref.read(directPaymentsApiProvider);
      final uid = api.currentUserId;
      final store = TopupKeyStore(await SharedPreferences.getInstance());
      final key = await store.keyFor(uid, _merchantId, amount, reference);
      await api.requestTopup(
        amount,
        reference: reference,
        merchantId: _merchantId,
        idempotencyKey: key,
      );
      await store.clear(uid, _merchantId);
      // Another signed-in account now owns the screen: the initiator's key is
      // cleared, but no completion is applied to a wallet that is not theirs.
      if (!mounted || api.currentUserId != uid) return;
      _amount.clear();
      _ref.clear();
      context.showAppSnackBar(l.walletTopupSent);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          e is TopupKeyStoreException || e is MissingPluginException
              ? l.walletErrKeyStore
              : directErrorText(l, e),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _viewReply(String path) async {
    final l = AppLocalizations.of(context);
    try {
      final url = await ref.read(directPaymentsApiProvider).topupProofUrl(path);
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        if (mounted) {
          context.showAppSnackBar(l.walletTopupReplyUnavailable, isError: true);
        }
      }
    } catch (_) {
      if (mounted) {
        context.showAppSnackBar(l.walletTopupReplyUnavailable, isError: true);
      }
    }
  }

  String _date(DateTime d) => DateFormat(
    'dd/MM/yyyy HH:mm',
    'en',
  ).format(tz.TZDateTime.from(d, tz.getLocation('Africa/Cairo')));

  // The app's one money rule, not this page's: a whole amount prints whole and
  // an amount carrying piastres prints them, so the balance reads 1250 beside
  // a fee of 12.50 on purpose. The sign is not this function's job - the
  // ledger row draws a +/- of its own - so the figure stays absolute here.
  String _money(AppLocalizations l, num v) =>
      isolateLtr(l.amountWithCurrency(formatMoney(v.abs()), l.currencySymbol));

  String _kind(AppLocalizations l, String k) => switch (k) {
    'topup' => l.walletKindTopup,
    'commission' => l.walletKindCommission,
    'delivery_commission' => l.walletKindDelivery,
    'commission_reversal' ||
    'delivery_commission_reversal' => l.walletKindReversal,
    _ => l.walletKindAdjust,
  };

  String _topupStatus(AppLocalizations l, String s) => switch (s) {
    'approved' => l.walletTopupApproved,
    'rejected' => l.walletTopupRejected,
    _ => l.walletTopupPending,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final w = _wallet;
    final s = _summary;
    final font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    return Scaffold(
      appBar: AppBar(
        // The title is one line in a fixed 56dp bar. At a large text scale it
        // does not fit and is clipped, so the bar grows with the scale.
        toolbarHeight: MediaQuery.textScalerOf(context).scale(kToolbarHeight),
        title: Text(l.walletTitle, style: TextStyle(fontFamily: font)),
        actions: [
          IconButton(
            onPressed: _busy || _loading ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: l.refresh,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || w == null || s == null
          ? ErrorState(message: directErrorText(l, _error), onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                children: [
                  const InsuranceEntryTile(
                    captain: false,
                    route: '/merchant-dashboard/insurance',
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 851's figures, each on its own line. The headline is
                          // المتاح (platform-held money minus commission owed);
                          // what the shop owes and what it is owed are separate
                          // numbers, not one ledger balance wearing the label.
                          Text(
                            l.walletAvailable,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          // The balance is one figure: it shrinks to fit
                          // rather than breaking at its decimal point, which is
                          // the shared rule in ReadableFitText(atomic: true) -
                          // the same one SummaryRow gives the cart and the
                          // checkout summary, not a copy written for this page.
                          if (s.available == null)
                            Text(
                              l.walletAvailableUnknown,
                              style: AppTextStyles.price,
                            )
                          else
                            ReadableFitText(
                              _money(l, s.available!),
                              style: AppTextStyles.price,
                              atomic: true,
                            ),
                          const SizedBox(height: AppSpacing.md),
                          _WalletFigure(
                            label: l.earnings,
                            value: _money(l, s.earnings),
                          ),
                          _WalletFigure(
                            label: l.walletCompensations,
                            value: _money(l, s.compensations),
                          ),
                          if (s.dues > 0 || !s.duesKnown)
                            _WalletFigure(
                              label: l.walletDues,
                              // Not known yet is not "owes nothing": the
                              // commission on a delivered order has not landed.
                              value: s.duesKnown
                                  ? _money(l, s.dues)
                                  : l.walletDuesUnknown,
                              isDebt: true,
                            ),
                          if (s.prepaidCredit > 0)
                            _WalletFigure(
                              label: l.walletPrepaidCredit,
                              value: _money(l, s.prepaidCredit),
                            ),
                          if (w.state != 'open') ...[
                            const SizedBox(height: AppSpacing.sm),
                            if (w.state != 'grace' ||
                                (w.graceEndsAt?.isAfter(DateTime.now()) ??
                                    false))
                              Text(switch (w.state) {
                                'locked' => l.walletStateLocked,
                                'warning' => l.walletStateWarning,
                                _ => l.walletStateGrace,
                              }),
                            if (!w.locked &&
                                w.graceEndsAt != null &&
                                w.graceEndsAt!.isAfter(DateTime.now()))
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  top: AppSpacing.sm,
                                ),
                                child: Text(
                                  l.walletGraceEnds(
                                    isolateLtr(_date(w.graceEndsAt!)),
                                  ),
                                ),
                              )
                            else if (!w.locked)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  top: AppSpacing.sm,
                                ),
                                child: Text(l.walletGraceNeutral),
                              ),
                            if (!w.locked && w.debtCap != null)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  top: AppSpacing.sm,
                                ),
                                child: Text(
                                  l.walletDebtCap(_money(l, w.debtCap!)),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  SupplyReceiptsCard(
                    receipts: _receipts,
                    range: _range,
                    rowsRange: _receiptsRange,
                    onRange: _setRange,
                    loading: _receiptsLoading,
                    error: _receiptsError,
                    onRetry: _loadReceipts,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  // No total is passed in: the section lists delivery-fee
                  // handoffs, and the only server sum available here is the
                  // receipts response's pending customer cash, which is a
                  // different quantity. A sum that does not belong to the rows
                  // under it is worse than no sum. A handoff total needs its own
                  // server field; until then this block shows the rows only.
                  PendingHandoffsSection(
                    key: _handoffsKey,
                    merchantId: _merchantId,
                  ),
                  // The captain's cash obligations and the one-hour
                  // extension only this shop can grant (749/854). Empty
                  // when no captain owes the shop cash.
                  RemittanceObligationsSection(
                    actor: RemittanceActor.merchant,
                    merchantId: _merchantId,
                  ),
                  if (_accounts.isEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        bottom: AppSpacing.md,
                      ),
                      child: Text(l.walletAccountsUnavailable),
                    ),
                  for (final a in _accounts)
                    Card(
                      margin: const EdgeInsetsDirectional.only(
                        bottom: AppSpacing.md,
                      ),
                      child: ListTile(
                        title: Text(platformAccountLabel(a, l)),
                        subtitle: Text(
                          isolateLtr(
                            a.identifier.replaceAllMapped(
                              RegExp(r'[@.\-_]'),
                              (m) => '${m[0]}\u200B',
                            ),
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: l.walletPayeeCopy,
                          icon: const Icon(Icons.copy),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: a.identifier),
                            );
                            if (context.mounted) {
                              context.showAppSnackBar(l.walletPayeeCopied);
                            }
                          },
                        ),
                      ),
                    ),
                  Text(
                    _accounts.isEmpty
                        ? l.walletTopupHelpNoDestination
                        : l.walletTopupHelp,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _WalletField(
                    controller: _amount,
                    label: l.walletTopupAmount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _WalletField(
                    controller: _ref,
                    label: l.walletTopupRef,
                    maxLength: 80,
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, AppSpacing.d48),
                    ),
                    onPressed: _busy ? null : _topup,
                    child: Text(
                      l.walletTopupAction,
                      style: TextStyle(fontFamily: font),
                    ),
                  ),
                  if (_topupsMerchantId == _merchantId &&
                      (_commissionTopups ?? const []).isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      l.walletTopupsTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final t in _commissionTopups!)
                      ListTile(
                        contentPadding: EdgeInsetsDirectional.zero,
                        title: ReadableFitText(
                          _money(l, t.amount),
                          atomic: true,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (t.status == 'approved' &&
                                t.approvedAmount != null &&
                                t.approvedAmount != t.amount)
                              Text(
                                '${l.walletTopupCreditedOf(_money(l, t.approvedAmount!), _money(l, t.amount))}\n${isolateLtr(_date(t.createdAt))}',
                              )
                            else
                              Text(
                                '${_topupStatus(l, t.status)}\n${isolateLtr(_date(t.createdAt))}',
                              ),
                            if ((t.reviewReason ?? '').isNotEmpty)
                              Text(l.walletTopupReason(t.reviewReason!)),
                            if ((t.reviewProofPath ?? '').isNotEmpty)
                              SizedBox(
                                width: double.infinity,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.receipt_long),
                                  label: Text(l.walletTopupViewReply),
                                  onPressed: () =>
                                      _viewReply(t.reviewProofPath!),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ] else if ((_commissionTopups == null ||
                          _topupsMerchantId != _merchantId) &&
                      w.topups.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      l.walletTopupsTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final t in w.topups)
                      ListTile(
                        contentPadding: EdgeInsetsDirectional.zero,
                        title: ReadableFitText(
                          _money(l, t.amount),
                          atomic: true,
                        ),
                        subtitle: Text(
                          '${_topupStatus(l, t.status)}\n${isolateLtr(_date(t.createdAt))}',
                        ),
                      ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    l.walletLedgerTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (w.ledger.isEmpty) Text(l.walletLedgerEmpty),
                  for (final e in w.ledger)
                    ListTile(
                      contentPadding: EdgeInsetsDirectional.zero,
                      title: Text(_kind(l, e.kind)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The signed amount is money and stays on one line.
                          // The reference and the date under it are prose and
                          // wrap as they always did.
                          ReadableFitText(
                            '${e.amount < 0 ? '-' : '+'}${_money(l, e.amount)}',
                            atomic: true,
                          ),
                          Text(
                            '${e.orderRef.isEmpty ? '' : '${isolateLtr(e.orderRef)}  '}${isolateLtr(_date(e.createdAt))}',
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/// One figure of the shop's wallet: the label says what the amount is, so no
/// sign or colour is invented for it. A debt is the only one drawn in red.
class _WalletFigure extends StatelessWidget {
  const _WalletFigure({
    required this.label,
    required this.value,
    this.isDebt = false,
  });

  final String label;
  final String value;
  final bool isDebt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isDebt ? theme.colorScheme.error : null;
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(color: color);
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
      color: color,
    );
    // At a large text scale the label and the amount cannot share one row:
    // the label then gets a column too narrow for its longest word and breaks
    // inside it ("Earni/ngs"). Measure first: when both fit, the row stays as
    // it is; when they do not, the amount drops below the label instead of
    // squeezing it.
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: AppSpacing.sm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scaler = MediaQuery.textScalerOf(context);
          double widthOf(String text, TextStyle? style) {
            final tp = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: Directionality.of(context),
              textScaler: scaler,
              maxLines: 1,
            )..layout();
            final w = tp.width;
            tp.dispose();
            return w;
          }

          final labelWidth = widthOf(label, labelStyle);
          final valueWidth = widthOf(value, valueStyle);
          const gap = AppSpacing.md;
          final fits = labelWidth + valueWidth + gap <= constraints.maxWidth;
          if (!fits) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: labelStyle),
                Text(value, style: valueStyle),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: Text(label, style: labelStyle)),
              Text(value, style: valueStyle),
            ],
          );
        },
      ),
    );
  }
}

/// A text field whose label sits inside the box while the box can hold it.
/// At a large text scale a long label is clipped to an ellipsis inside the
/// decoration, so it moves above the field instead - the content does not
/// change, the space does.
class _WalletField extends StatelessWidget {
  const _WalletField({
    required this.controller,
    required this.label,
    this.keyboardType,
    this.maxLength,
  });

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboardType;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final style = theme.textTheme.bodyLarge;
        final tp = TextPainter(
          text: TextSpan(text: label, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final fits = tp.width + 32 <= constraints.maxWidth;
        tp.dispose();
        if (fits) {
          return TextField(
            controller: controller,
            keyboardType: keyboardType,
            maxLength: maxLength,
            decoration: InputDecoration(labelText: label),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.xs),
            TextField(
              controller: controller,
              keyboardType: keyboardType,
              maxLength: maxLength,
              decoration: const InputDecoration(),
            ),
          ],
        );
      },
    );
  }
}
