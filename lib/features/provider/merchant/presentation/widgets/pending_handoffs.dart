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
  const PendingHandoffsSection({super.key, this.merchantId});
  final String? merchantId;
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
    final theme = Theme.of(context);
    final warn = theme.brightness == Brightness.dark
        ? AppColors.warningDark
        : AppColors.warningLight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
