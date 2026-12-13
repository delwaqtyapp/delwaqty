import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

String handoffErrorText(AppLocalizations l, Object? error) => switch (error) {
  DirectPaymentException(code: 'NOT_FOUND') => l.handoffErrNotFound,
  DirectPaymentException(code: 'INVALID_STATE') => l.handoffErrState,
  // 1347 splits the one INVALID_STATE answer into two, each with its own reason.
  // Both carry the server's own sentence as the client string: the server wrote
  // it for the party reading it, and it is the only place that knows which of the
  // two happened. A generic failure here would tell a merchant standing in front
  // of a customer nothing he can do, which is what these codes exist to avoid.
  DirectPaymentException(code: 'COMPLAINT_OPEN') => l.handoffErrComplaintOpen,
  DirectPaymentException(code: 'CAPTAIN_CHANGED') => l.handoffErrCaptainChanged,
  DirectPaymentException(code: 'RATE_LIMITED') => l.directRate,
  DirectPaymentException(code: 'REASON_REQUIRED') => l.handoffReasonShort,
  _ => l.directError,
};

/// Open delivery-fee handoffs for the signed-in driver or merchant: confirm the
/// money changed hands, or (driver only, before confirming) report a problem.
/// Shows nothing when there are none, and a retry line when loading failed.
/// When [merchantId] is given (a shop's wallet page) only that shop's handoffs
/// are shown, so one shop's page never implies another shop's obligation;
/// otherwise every handoff is labeled with its shop when the server names it.
class PendingHandoffsSection extends ConsumerStatefulWidget {
  const PendingHandoffsSection({super.key, this.merchantId, this.pendingTotal});
  final String? merchantId;

  /// The server's sum for the money still held with the captain, when the page
  /// already has it. Read, never recomputed: the rows below are one endpoint's
  /// list and this figure is the server's answer, so if the two ever disagree
  /// the screen shows the server's number and does not add anything up itself.
  /// Null (server did not send it, or the page has no such response) renders
  /// no sum line at all - unknown is never drawn as 0.
  ///
  /// The rows and this figure describe the same money from two calls
  /// (`my_pending_handoffs` and the receipts response), so a disagreement is a
  /// bug in one of the two endpoints. It is logged with both numbers and the
  /// order ids rather than designed around, and the displayed number stays the
  /// server's either way: nothing here is added up for the merchant to see.
  final double? pendingTotal;
  @override
  ConsumerState<PendingHandoffsSection> createState() =>
      PendingHandoffsSectionState();
}

class PendingHandoffsSectionState
    extends ConsumerState<PendingHandoffsSection> {
  List<PendingHandoff> _items = const [];
  bool _busy = false, _failed = false;

  /// Which account the visible rows belong to, and the latest load's
  /// generation. Financial rows for one account must never be shown to
  /// another, and an older response must never overwrite a newer one.
  String? _itemsUid;
  int _gen = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Public so a parent page refreshing its own data refreshes these too.
  Future<void> reload() => _load();

  Future<void> _load() async {
    final gen = ++_gen;
    final api = ref.read(directPaymentsApiProvider);
    final uid = api.currentUserId;
    if (uid != _itemsUid && _itemsUid != null && mounted) {
      // The account changed since the visible rows were loaded: clear them
      // before anything for the new account arrives.
      setState(() {
        _items = const [];
        _itemsUid = null;
      });
    }
    try {
      final items = await api.pendingHandoffs();
      // Drop the response if a newer reload started or the signed-in account
      // changed while it was in flight.
      if (!mounted || gen != _gen || uid != api.currentUserId) return;
      setState(() {
        _items = items;
        _itemsUid = uid;
        _failed = false;
      });
    } catch (_) {
      if (mounted && gen == _gen) setState(() => _failed = true);
    }
  }

  /// The rows this page may show. A shop-scoped page hides rows the server
  /// attributes to another shop or cannot attribute yet.
  List<PendingHandoff> get _shown {
    final scope = widget.merchantId;
    if (scope == null || scope.isEmpty) return _items;
    return _items.where((e) => e.merchantId == scope).toList(growable: false);
  }

  /// Shop scoping needs the server shop-context field (migration 539). While
  /// the server predates it, every row is unattributed; rather than showing a
  /// false empty state on a shop's wallet, say so and offer a retry.
  bool get _scopeUnavailable {
    final scope = widget.merchantId;
    return scope != null &&
        scope.isNotEmpty &&
        _items.isNotEmpty &&
        _items.every((e) => e.merchantId == null);
  }

  /// Debug-only consistency check between the two endpoints that describe the
  /// same money. It never throws and never changes what is painted: a mismatch
  /// is a server bug, and a merchant should not lose the number because two
  /// responses landed a moment apart. The numbers and the order ids go to the
  /// log so the bug can be found instead of guessed at.
  void _checkPendingTotal(List<PendingHandoff> shown) {
    final total = widget.pendingTotal;
    if (total == null) return;
    var rows = 0.0;
    for (final h in shown) {
      rows += h.amount;
    }
    if ((rows - total).abs() < 0.005) return;
    final ids = shown.map((h) => h.orderId).join(',');
    final msg = 'pending_total mismatch: server=$total rows=$rows ids=$ids';
    assert(() {
      debugPrint(msg);
      return true;
    }());
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    final l = AppLocalizations.of(context);
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) context.showAppSnackBar(done);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(handoffErrorText(l, e), isError: true);
        // The handoff may have changed on the other side: show the real state.
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Order reference and amount, one line, always rendered left-to-right.
  String _detail(AppLocalizations l, PendingHandoff h) =>
      '${h.orderRef} · ${l.amountWithCurrency(h.amount.toStringAsFixed(2), l.currencySymbol)}';

  Future<void> _complain(PendingHandoff h) async {
    final l = AppLocalizations.of(context);
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ComplaintDialog(detail: _detail(l, h)),
    );
    if (reason == null || !mounted) return;
    await _run(
      () => ref
          .read(directPaymentsApiProvider)
          .handoffComplaint(h.orderId, reason),
      l.handoffComplaintSent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final uidNow = ref.read(directPaymentsApiProvider).currentUserId;
    if (_itemsUid != null && uidNow != _itemsUid) {
      // The signed-in account changed: never paint another account's rows;
      // reload for the new account (which also clears the old ones).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
      return const SizedBox.shrink();
    }
    if (_failed) {
      return Card(
        margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
        child: ListTile(
          title: Text(l.handoffLoadFailed),
          trailing: TextButton(onPressed: _load, child: Text(l.retry)),
        ),
      );
    }
    if (_scopeUnavailable) {
      return Card(
        margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
        child: ListTile(
          title: Text(l.handoffScopeUnknown),
          trailing: TextButton(onPressed: _load, child: Text(l.retry)),
        ),
      );
    }
    final shown = _shown;
    if (shown.isEmpty) return const SizedBox.shrink();
    _checkPendingTotal(shown);
    final theme = Theme.of(context);
    final warn = theme.brightness == Brightness.dark
        ? AppColors.warningDark
        : AppColors.warningLight;
    // The amber treatment from the approved mockup. This money is not in the
    // total above, and the heading plus the sentence are the two things that
    // stop a merchant adding the figures and believing he is short. One list,
    // one place: the receipts card deliberately renders no block of its own.
    // The amber framing is the shop's: it says this money is not in the total
    // above, and the heading speaks of money the captain still holds. On the
    // driver's own list there is no total above and the captain is the reader,
    // so those two lines would both be false; the plain list is what that page
    // shows, exactly as before this block existed.
    final shopScope =
        widget.merchantId != null && widget.merchantId!.isNotEmpty;
    final amberBg = theme.brightness == Brightness.dark
        ? const Color(0xFF3A2E12)
        : const Color(0xFFFFF7E0);
    final amberLine = theme.brightness == Brightness.dark
        ? const Color(0xFF8A6A1F)
        : const Color(0xFFE9B949);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          shopScope
              ? l.supplyReceiptsWithCaptain
              : l.supplyReceiptsDriverHeading,
          textAlign: TextAlign.start,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFamily: theme.textTheme.bodyMedium?.fontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          shopScope
              ? l.supplyReceiptsWithCaptainNote
              : l.supplyReceiptsDriverNote,
          textAlign: TextAlign.start,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: theme.textTheme.bodyMedium?.fontFamily,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (widget.pendingTotal != null) ...[
          const SizedBox(height: AppSpacing.sm),
          // Label first, amount after it, read as one phrase: "still with
          // the captain: 65.50". A merchant reads one sentence about one
          // number, not a column to add up. The label takes the start edge,
          // where the heading and the sentence above it already sit.
          Row(
            children: [
              Text(
                l.supplyReceiptsCaptainTotal,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: theme.textTheme.bodyMedium?.fontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                isolateLtr(
                  l.amountWithCurrency(
                    widget.pendingTotal!.toStringAsFixed(2),
                    l.currencySymbol,
                  ),
                ),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontFamily: theme.textTheme.bodyMedium?.fontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        for (final h in shown)
          Card(
            margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.md),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isolateLtr(h.orderRef),
                    style: theme.textTheme.titleMedium,
                  ),
                  if ((widget.merchantId == null ||
                          widget.merchantId!.isEmpty) &&
                      (h.merchantName?.isNotEmpty ?? false))
                    Text(l.handoffShopLabel(h.merchantName!)),
                  Text(
                    isolateLtr(
                      l.amountWithCurrency(
                        h.amount.toStringAsFixed(2),
                        l.currencySymbol,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (h.hasComplaint)
                    Text(
                      l.handoffUnderReview,
                      style: theme.textTheme.bodyMedium?.copyWith(color: warn),
                    )
                  else if (h.myConfirmed)
                    Text(l.handoffWaitingOther)
                  else ...[
                    Text(
                      h.isDriver
                          ? l.handoffAwaitDriver
                          : l.handoffAwaitMerchant,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(AppSpacing.d48),
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: AppSpacing.md,
                        ),
                        textStyle: TextStyle(
                          fontFamily: theme.textTheme.bodyMedium?.fontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              if (!await directConfirm(
                                    context,
                                    h.isDriver
                                        ? l.handoffConfirmDriver
                                        : l.handoffConfirm,
                                    l.handoffConfirmBody,
                                    detail: _detail(l, h),
                                  ) ||
                                  !mounted) {
                                return;
                              }
                              await _run(
                                () => ref
                                    .read(directPaymentsApiProvider)
                                    .confirmHandoff(h.orderId),
                                l.handoffDone,
                              );
                            },
                      child: Text(
                        h.isDriver ? l.handoffConfirmDriver : l.handoffConfirm,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    // Only the driver can report, and only before confirming.
                    if (h.isDriver)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: _busy ? null : () => _complain(h),
                          child: Text(l.handoffComplain),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
    if (!shopScope) return body;
    return Container(
      padding: const EdgeInsetsDirectional.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: amberBg,
        border: Border.all(color: amberLine),
        borderRadius: BorderRadius.circular(AppSpacing.md),
      ),
      child: body,
    );
  }
}

/// Owns its controller for the whole dialog lifetime, keeps itself open and
/// shows an inline message while the reason is too short. [detail] names the
/// order the report is about (reference and amount), rendered left-to-right.
class _ComplaintDialog extends StatefulWidget {
  const _ComplaintDialog({this.detail});
  final String? detail;
  @override
  State<_ComplaintDialog> createState() => _ComplaintDialogState();
}

class _ComplaintDialogState extends State<_ComplaintDialog> {
  final _controller = TextEditingController();
  bool _tooShort = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _controller.text.trim();
    if (reason.length < 3) {
      setState(() => _tooShort = true);
      return;
    }
    Navigator.pop(context, reason);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // scrollable keeps the focused field and its inline error in view while
    // the actions stay reachable when text is large or the keyboard is open.
    return AlertDialog(
      scrollable: true,
      title: Text(l.handoffComplain),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.detail != null && widget.detail!.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
              child: Text(
                isolateLtr(widget.detail!),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          TextField(
            controller: _controller,
            maxLength: 300,
            // Two visible lines keep the inline error on screen at large
            // text scales; the field itself scrolls for longer reasons.
            maxLines: 2,
            buildCounter: (
              _, {
              required currentLength,
              required isFocused,
              maxLength,
            }) => null,
            onChanged: (_) {
              if (_tooShort) setState(() => _tooShort = false);
            },
            decoration: InputDecoration(
              hintText: l.handoffReasonHint,
              errorText: _tooShort ? l.handoffReasonShort : null,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            l.cancel,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            ),
          ),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(
            textStyle: TextStyle(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(l.handoffComplain),
        ),
      ],
    );
  }
}
