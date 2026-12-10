import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/commerce/data/refund_requests_api.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Screen-scoped on purpose: the answer is cached for as long as the page that
/// shows it lives, and no longer. A refund row can be written after the first
/// read returns null, so the cache is bounded to the screen and invalidated at
/// the two moments a row can appear (a cancellation completing, a refresh).
final refundRequestForOrderProvider = FutureProvider.autoDispose
    .family<RefundRequest?, String>(
      (ref, orderId) => RefundRequestsApi().latestForOrder(orderId),
    );

/// Whether the customer can ask for a refund on this order right now. The
/// server re-checks everything (delivered, paid, 14-day window).
bool canRequestRefund(Order order, RefundRequest? latest) {
  if (order.status != OrderStatus.delivered) return false;
  if (order.paymentStatus != PaymentStatus.paid) return false;
  if (DateTime.now().difference(order.createdAt) > const Duration(days: 14)) {
    return false;
  }
  return latest == null || latest.status == 'rejected';
}

String refundReasonLabel(AppLocalizations l10n, String code) => switch (code) {
  'missing_item' => l10n.refundReasonMissingItem,
  'wrong_item' => l10n.refundReasonWrongItem,
  'quality' => l10n.refundReasonQuality,
  'late' => l10n.refundReasonLate,
  'damaged' => l10n.refundReasonDamaged,
  _ => l10n.refundReasonOther,
};

/// The one line a customer sees for a refund request.
///
/// Only two statuses say money is owed: `approved` (the review credited it) and
/// `settled_cash` (the handover was recorded). `pending` is a decision nobody has
/// made yet - showing it as money owed promises a customer something no one
/// approved - and any status this build does not know reads the same way, never
/// as a refusal.
///
/// One pending row is different, and it is the platform's own: a cancellation
/// refund the platform filed carries `obligation_kind` (978), so nobody is
/// deciding it - the platform already owes it and it is settled in cash. That row
/// says so. A customer's own pending request keeps saying it is under review,
/// because that is what it is.
String refundStatusText(AppLocalizations l10n, RefundRequest r) {
  final value = r.approvedAmount ?? r.amount;
  final amount = value.toStringAsFixed(2);
  return switch (r.status) {
    'approved' => '${l10n.refundStatusApproved} $amount',
    'settled_cash' => '${l10n.refundStatusSettledCash} $amount',
    // The platform filed this one: it is owed, and it is not under review.
    'pending' when r.isPlatformObligation =>
      '${l10n.refundStatusObligationOwed} $amount',
    'rejected' =>
      '${l10n.refundStatusRejected}${(r.reviewNote ?? '').isEmpty ? '' : ': ${r.reviewNote}'}',
    _ => l10n.refundStatusPending,
  };
}

String refundErrorText(AppLocalizations l10n, Object e) {
  final code = e is RefundException ? e.code : '';
  return switch (code) {
    'ALREADY_REQUESTED' => l10n.refundErrorAlready,
    'WINDOW_EXPIRED' => l10n.refundErrorWindow,
    'NOT_DELIVERED' ||
    'NOT_REFUNDABLE' ||
    'TOO_MANY_REQUESTS' => l10n.refundErrorNotEligible,
    _ => l10n.refundErrorGeneric,
  };
}

class RefundRequestSection extends ConsumerStatefulWidget {
  const RefundRequestSection({super.key, required this.order});

  final Order order;

  @override
  ConsumerState<RefundRequestSection> createState() =>
      _RefundRequestSectionState();
}

class _RefundRequestSectionState extends ConsumerState<RefundRequestSection> {
  bool _busy = false;

  Future<({String code, String? details})?> _ask(AppLocalizations l10n) {
    var code = refundReasonCodes.first;
    final details = TextEditingController();
    return showDialog<({String code, String? details})>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => GlassDialog(
          genieAsset: GenieKind.error.path,
          title: Text(l10n.refundRequestTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RadioGroup<String>(
                  groupValue: code,
                  onChanged: (v) => setLocal(() => code = v ?? code),
                  child: Column(
                    children: [
                      for (final c in refundReasonCodes)
                        RadioListTile<String>(
                          value: c,
                          title: Text(refundReasonLabel(l10n, c)),
                          contentPadding: EdgeInsets.zero,
                        ),
                    ],
                  ),
                ),
                TextField(
                  controller: details,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: InputDecoration(hintText: l10n.refundDetailsHint),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(ctx)
                      .pop((code: code, details: details.text.trim())),
              child: Text(l10n.refundSubmit),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    final picked = await _ask(l10n);
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await RefundRequestsApi().request(
        orderId: widget.order.id,
        reasonCode: picked.code,
        details: picked.details,
      );
      ref.invalidate(refundRequestForOrderProvider(widget.order.id));
      if (mounted) context.showAppSnackBar(l10n.refundRequestSent);
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(refundErrorText(l10n, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final order = widget.order;
    // The owed line is not tied to a delivered order: a cancelled paid order is
    // exactly where the platform owes the customer money. Only the request
    // button needs the delivered state.
    final request = ref.watch(refundRequestForOrderProvider(order.id));
    final latest = request.asData?.value;
    final lines = <Widget>[];
    // A failed read renders nothing, and nothing is what a customer who is owed
    // nothing sees. So the failure says so, and says it where the refund line
    // would have been - with the way to ask again.
    if (request.hasError) {
      lines.add(
        Card(
          child: ListTile(
            leading: const Icon(Icons.error_outline_rounded),
            title: Text(appErrorText(context, request.error)),
            trailing: TextButton(
              onPressed: () =>
                  ref.invalidate(refundRequestForOrderProvider(order.id)),
              child: Text(l10n.retry),
            ),
          ),
        ),
      );
    }
    if (latest != null) {
      final text = refundStatusText(l10n, latest);
      lines.add(
        Card(
          child: ListTile(
            leading: const Icon(Icons.currency_exchange_rounded),
            title: Text(text),
          ),
        ),
      );
    }
    if (!request.hasError && canRequestRefund(order, latest)) {
      lines.add(
        OutlinedButton.icon(
          onPressed: _busy ? null : _submit,
          icon: const Icon(Icons.currency_exchange_rounded),
          label: Text(l10n.refundRequestTitle),
        ),
      );
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: lines,
      ),
    );
  }
}
