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
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pending_handoffs.dart';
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
      // A wallet refresh refreshes the handoffs on the same page too.
      _handoffsKey.currentState?.reload();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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

  String _money(AppLocalizations l, num v) => isolateLtr(
    l.amountWithCurrency(v.abs().toStringAsFixed(2), l.currencySymbol),
  );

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
                          Text(
                            s.available == null
                                ? l.walletAvailableUnknown
                                : _money(l, s.available!),
                            style: AppTextStyles.price,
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
                  PendingHandoffsSection(
                    key: _handoffsKey,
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
                        title: Text(
                          a.method == 'instapay'
                              ? l.walletAccountInstapay
                              : l.walletAccountVodafone,
                        ),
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
                        title: Text(_money(l, t.amount)),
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
                        title: Text(_money(l, t.amount)),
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
                      subtitle: Text(
                        '${e.amount < 0 ? '-' : '+'}${_money(l, e.amount)}\n${e.orderRef.isEmpty ? '' : '${isolateLtr(e.orderRef)}  '}${isolateLtr(_date(e.createdAt))}',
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
