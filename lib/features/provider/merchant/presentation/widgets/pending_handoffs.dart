import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

String handoffErrorText(AppLocalizations l, Object? error) {
  // The 833 read RPC raises for an explicit shop id that is not the caller's,
  // on purpose: an empty list there would read as "nothing owed".
  if ((error?.toString() ?? '').contains('not_authorized')) {
    return l.remitNotAuthorized;
  }
  return switch (error) {
    DirectPaymentException(code: 'NOT_FOUND') => l.handoffErrNotFound,
    DirectPaymentException(code: 'INVALID_STATE') => l.handoffErrState,
    DirectPaymentException(code: 'RATE_LIMITED') => l.directRate,
    DirectPaymentException(code: 'REASON_REQUIRED') => l.handoffReasonShort,
    _ => l.directError,
  };
}

/// Which side is reading the list. The state itself is always the server's
/// verdict (833 `_obligation_state`); this only picks the read RPC, the wording
/// and which buttons a row gets.
enum HandoffRole { merchant, captain }

/// Open remittance obligations for the signed-in shop or captain, read from the
/// 833 RPCs: `merchant_list_open_obligations` on a shop's page and
/// `captain_open_obligations` on the captain's.
///
/// Everything shown comes from the server: the state, the amount, the order
/// reference and the minutes left (`minutes_until_due`, measured on the server
/// clock). Nothing here is computed from the phone's clock, because a wrong
/// clock would show a captain inside a window the server has already closed.
///
/// An empty result is normal and renders as nothing at all; a failed read
/// renders a retry line. The two must never look the same.
class PendingHandoffsSection extends ConsumerStatefulWidget {
  const PendingHandoffsSection({
    super.key,
    this.merchantId,
    this.role = HandoffRole.captain,
  });

  /// The shop this page is scoped to. It is passed straight to the RPC, which
  /// refuses a shop that is not the caller's rather than returning no rows.
  final String? merchantId;
  final HandoffRole role;

  @override
  ConsumerState<PendingHandoffsSection> createState() =>
      PendingHandoffsSectionState();
}

class PendingHandoffsSectionState
    extends ConsumerState<PendingHandoffsSection> {
  List<OpenObligation> _items = const [];
  bool _busy = false, _failed = false;
  Object? _error;

  /// Which account the visible rows belong to, and the latest load's
  /// generation. Money rows for one account must never be shown to another,
  /// and an older response must never overwrite a newer one.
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
      final items = widget.role == HandoffRole.merchant
          ? await api.merchantOpenObligations(merchantId: widget.merchantId)
          : await api.captainOpenObligations();
      // Drop the response if a newer reload started or the signed-in account
      // changed while it was in flight.
      if (!mounted || gen != _gen || uid != api.currentUserId) return;
      setState(() {
        _items = items;
        _itemsUid = uid;
        _failed = false;
        _error = null;
      });
    } catch (e) {
      if (mounted && gen == _gen) {
        setState(() {
          _failed = true;
          // The server raises `not_authorized` for a shop that is not the
          // caller's. Keep it as a code so the card says exactly that, and
          // never let it read as "nothing owed".
          _error = e.toString().contains('not_authorized')
              ? const DirectPaymentException('not_authorized')
              : e;
        });
      }
    }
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
        // The row may have changed on the other side: show the real state.
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Order reference and amount, one line, always rendered left-to-right.
  String _detail(AppLocalizations l, OpenObligation o) {
    final ref = o.orderRef ?? l.remitOrderFallback;
    return '$ref · '
        '${l.amountWithCurrency(o.amount.toStringAsFixed(2), l.currencySymbol)}';
  }

  Future<void> _complain(OpenObligation o) async {
    final l = AppLocalizations.of(context);
    final orderId = o.orderId;
    if (orderId == null) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ComplaintDialog(detail: _detail(l, o)),
    );
    if (reason == null || !mounted) return;
    await _run(
      () =>
          ref.read(directPaymentsApiProvider).handoffComplaint(orderId, reason),
      l.handoffComplaintSent,
    );
  }

  Future<void> _confirm(OpenObligation o) async {
    final l = AppLocalizations.of(context);
    final orderId = o.orderId;
    // 833 ships the order path only; a ride obligation has no order to confirm.
    if (orderId == null) return;
    final label = widget.role == HandoffRole.merchant
        ? l.remitConfirmShop
        : l.remitConfirmCaptain;
    if (!await directConfirm(
          context,
          label,
          l.handoffConfirmBody,
          detail: _detail(l, o),
        ) ||
        !mounted) {
      return;
    }
    await _run(
      () => ref.read(directPaymentsApiProvider).confirmHandoff(orderId),
      l.handoffDone,
    );
  }

  Future<void> _grantHour(OpenObligation o) => _run(
    () => ref
        .read(directPaymentsApiProvider)
        .grantRemittanceExtension(o.obligationId),
    AppLocalizations.of(context).remitExtensionGranted,
  );

  Future<void> _ask(OpenObligation o) => _run(
    () => ref
        .read(directPaymentsApiProvider)
        .requestRemittanceExtension(o.obligationId),
    AppLocalizations.of(context).remitRequestSent,
  );

  Future<void> _askCode(OpenObligation o) => _run(
    () => ref
        .read(directPaymentsApiProvider)
        .requestRemittanceCode(o.obligationId),
    AppLocalizations.of(context).remitRequestSent,
  );

  Widget _secondary(String label, VoidCallback onPressed) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton(onPressed: _busy ? null : onPressed, child: Text(label)),
  );

  /// The row's line of text. An unknown state is a server bug, not something to
  /// guess at: it renders the reference and amount only, with no buttons.
  String? _stateText(AppLocalizations l, OpenObligation o) {
    if (o.isDisputed) return l.remitStateDisputed;
    if (widget.role == HandoffRole.merchant) {
      return switch (o.state) {
        'awaiting_handover' => l.remitStateAwaitingHandoverShop,
        'overdue_captain' => l.remitStateOverdueCaptainShop,
        'awaiting_merchant' => l.remitStateAwaitingMerchantShop,
        'overdue_merchant' => l.remitStateOverdueMerchantShop,
        _ => null,
      };
    }
    return switch (o.state) {
      'awaiting_handover' => l.remitStateAwaitingHandoverCaptain,
      'overdue_captain' => l.remitStateOverdueCaptainCard,
      'awaiting_merchant' => l.remitStateAwaitingMerchantCaptain,
      'overdue_merchant' => l.remitStateOverdueMerchantCaptain,
      _ => null,
    };
  }

  /// Minutes left, from the server's clock. Negative means late.
  ///
  /// On the captain's card `overdue_merchant` is the shop's delay, so the line
  /// names the shop rather than telling him his own deadline has passed.
  String? _dueText(AppLocalizations l, OpenObligation o) {
    if (o.isDisputed || o.state == 'confirmed') return null;
    final m = o.minutesUntilDue;
    if (m >= 0) return l.remitDueInMinutes(m);
    if (widget.role == HandoffRole.captain && o.shopIsLate) {
      return l.remitShopLateByMinutes(-m);
    }
    return l.remitOverdueByMinutes(-m);
  }

  List<Widget> _actions(AppLocalizations l, OpenObligation o, ThemeData theme) {
    if (o.isDisputed) return const [];
    final buttons = <Widget>[];
    if (widget.role == HandoffRole.merchant) {
      // The two states where the shop has work to do. A ride obligation has no
      // order to confirm, so it gets no button rather than a dead one.
      if (o.awaitingShop && o.orderId != null) {
        buttons.add(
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
            onPressed: _busy ? null : () => _confirm(o),
            child: Text(l.remitConfirmShop, textAlign: TextAlign.center),
          ),
        );
      }
      // Optional, the shop's call: one hour more for a captain who is late.
      if (o.captainIsLate) {
        buttons.add(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: _busy ? null : () => _grantHour(o),
              child: Text(l.remitGrantHour),
            ),
          ),
        );
      }
      return buttons;
    }
    // Captain: before he hands over, marking it is the action. A ride
    // obligation has no order to confirm, so it stays read-only.
    if (o.awaitingCaptainHandover && o.orderId != null) {
      buttons.add(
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
          onPressed: _busy ? null : () => _confirm(o),
          child: Text(l.remitConfirmCaptain, textAlign: TextAlign.center),
        ),
      );
    }
    // Late: he may ask the shop for more time. It is a request, not a grant,
    // so it never moves the deadline on this side. Keyed by the obligation, so
    // it works for a ride obligation too.
    if (o.captainIsLate) {
      buttons.add(_secondary(l.remitRequestExtension, () => _ask(o)));
      // Filing a complaint is only possible before he confirms, and it is not
      // offered on overdue_merchant: the shop's silence is not his fault.
      if (o.orderId != null) {
        buttons.add(_secondary(l.remitComplainCaptain, () => _complain(o)));
      }
    }
    // Once he has handed the cash over, the shop's confirmation is out of his
    // hands: asking for a code is the one thing he can still do, so he is
    // never left with a card that has no way forward.
    if (o.awaitingShop) {
      buttons.add(_secondary(l.remitRequestCode, () => _askCode(o)));
    }
    return buttons;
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
          // A network failure says what could not be loaded; a server code
          // says its own line, not_authorized included.
          title: Text(
            _error is DirectPaymentException
                ? handoffErrorText(l, _error)
                : l.remitLoadFailed,
          ),
          trailing: TextButton(onPressed: _load, child: Text(l.retry)),
        ),
      );
    }
    // `confirmed` means the money is settled or the shop confirmed receipt:
    // the row is done and leaves the card on both sides.
    final rows = _items
        .where((o) => o.state != 'confirmed')
        .toList(growable: false);
    if (rows.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final warn = theme.brightness == Brightness.dark
        ? AppColors.warningDark
        : AppColors.warningLight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final o in rows) _card(l, o, theme, warn),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }

  Widget _card(
    AppLocalizations l,
    OpenObligation o,
    ThemeData theme,
    Color warn,
  ) {
    final actions = _actions(l, o, theme);
    final stateText = _stateText(l, o);
    final dueText = _dueText(l, o);
    // Whose lateness is this, on whose screen? On the captain's card
    // `overdue_merchant` is the shop's delay and is never painted as his
    // failure: it gets the attention colour, not the error colour, and no
    // bold, so the card never reads as if he did something wrong.
    final late = widget.role == HandoffRole.merchant
        ? o.captainIsLate || o.shopIsLate
        : o.captainIsLate;
    final shopDelay = widget.role == HandoffRole.captain && o.shopIsLate;
    final counterparty = widget.role == HandoffRole.merchant
        ? o.counterpartyName ?? l.remitCaptainFallback
        : o.owedTo == 'platform'
        ? l.remitOwedToPlatform
        : o.counterpartyName;
    return Card(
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
              isolateLtr(o.orderRef ?? l.remitOrderFallback),
              style: theme.textTheme.titleMedium,
            ),
            if (counterparty != null && counterparty.isNotEmpty)
              Text(counterparty),
            Text(
              isolateLtr(
                l.amountWithCurrency(
                  o.amount.toStringAsFixed(2),
                  l.currencySymbol,
                ),
              ),
            ),
            if (stateText != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: AppSpacing.xs),
                child: Text(
                  stateText,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: o.isDisputed || shopDelay
                        ? warn
                        : late
                        ? theme.colorScheme.error
                        : null,
                    fontWeight: late || o.isDisputed ? FontWeight.w700 : null,
                  ),
                ),
              ),
            if (dueText != null)
              Text(
                dueText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: o.minutesUntilDue < 0
                      ? shopDelay
                            ? warn
                            : theme.colorScheme.error
                      : theme.textTheme.bodySmall?.color,
                ),
              ),
            if (o.extensionRequestedAt != null)
              Text(
                widget.role == HandoffRole.merchant
                    ? l.remitExtensionRequestedShop
                    : l.remitExtensionRequestedCaptain,
                style: theme.textTheme.bodySmall,
              ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              ...actions,
            ],
          ],
        ),
      ),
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
