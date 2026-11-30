import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
class PendingHandoffsSection extends ConsumerStatefulWidget {
  const PendingHandoffsSection({super.key});
  @override
  ConsumerState<PendingHandoffsSection> createState() =>
      _PendingHandoffsSectionState();
}

class _PendingHandoffsSectionState
    extends ConsumerState<PendingHandoffsSection> {
  List<PendingHandoff> _items = const [];
  bool _busy = false, _failed = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await ref.read(directPaymentsApiProvider).pendingHandoffs();
      if (mounted) {
        setState(() {
          _items = items;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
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
        // The handoff may have changed on the other side: show the real state.
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _complain(PendingHandoff h) async {
    final l = AppLocalizations.of(context);
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _ComplaintDialog(),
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
    if (_failed) {
      return Card(
        margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.md),
        child: ListTile(
          title: Text(l.handoffLoadFailed),
          trailing: TextButton(onPressed: _load, child: Text(l.retry)),
        ),
      );
    }
    if (_items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final h in _items)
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
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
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
/// shows an inline message while the reason is too short.
class _ComplaintDialog extends StatefulWidget {
  const _ComplaintDialog();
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
    return AlertDialog(
      title: Text(l.handoffComplain),
      content: TextField(
        controller: _controller,
        maxLength: 300,
        maxLines: 3,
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
