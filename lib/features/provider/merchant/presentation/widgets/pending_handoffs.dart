import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_common.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Open delivery-fee handoffs for the signed-in driver or merchant: confirm the
/// money changed hands, or report a problem. Shows nothing when there are none.
class PendingHandoffsSection extends ConsumerStatefulWidget {
  const PendingHandoffsSection({super.key});
  @override
  ConsumerState<PendingHandoffsSection> createState() =>
      _PendingHandoffsSectionState();
}

class _PendingHandoffsSectionState
    extends ConsumerState<PendingHandoffsSection> {
  List<PendingHandoff> _items = const [];
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await ref.read(directPaymentsApiProvider).pendingHandoffs();
      if (mounted) setState(() => _items = items);
    } catch (_) {
      if (mounted) setState(() => _items = const []);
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
        context.showAppSnackBar(directErrorText(l, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _complain(PendingHandoff h) async {
    final l = AppLocalizations.of(context);
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.handoffComplain),
        content: TextField(
          controller: controller,
          maxLength: 300,
          maxLines: 3,
          decoration: InputDecoration(hintText: l.handoffReasonHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(l.handoffComplain),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.length < 3 || !mounted) return;
    await _run(
      () => ref
          .read(directPaymentsApiProvider)
          .handoffComplaint(h.orderId, reason),
      l.handoffComplaintSent,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final h in _items)
          Card(
            child: Padding(
              padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isolateLtr(h.orderRef),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    isolateLtr(
                      l.amountWithCurrency(
                        h.amount.toStringAsFixed(2),
                        l.currencySymbol,
                      ),
                    ),
                  ),
                  Text(h.isDriver ? l.handoffConfirmDriver : l.handoffConfirm),
                  const SizedBox(height: AppSpacing.sm),
                  if (!h.myConfirmed && !h.hasComplaint)
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, AppSpacing.d48),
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
                      ),
                    ),
                  if (!h.hasComplaint)
                    TextButton(
                      onPressed: _busy ? null : () => _complain(h),
                      child: Text(l.handoffComplain),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }
}
