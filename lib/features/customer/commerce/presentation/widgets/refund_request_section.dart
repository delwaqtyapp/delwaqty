import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/commerce/data/refund_requests_api.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

final refundRequestForOrderProvider =
    FutureProvider.family<RefundRequest?, String>(
      (ref, orderId) => RefundRequestsApi().latestForOrder(orderId),
    );

/// Server verdict on whether this order can be returned for cash (724).
/// The app checks it before offering a return, so a food/drink order never
/// shows a return button and the warning is shown with the real amounts.
final cashReturnEligibilityProvider =
    FutureProvider.family<ReturnEligibility?, String>(
      (ref, orderId) => RefundRequestsApi().returnEligibility(orderId),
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

String refundErrorText(AppLocalizations l10n, Object e) {
  final code = e is RefundException ? e.code : '';
  return switch (code) {
    'ALREADY_REQUESTED' => l10n.refundErrorAlready,
    'WINDOW_EXPIRED' => l10n.refundErrorWindow,
    'FOOD_OR_DRINK' => l10n.returnFoodNotAllowed,
    'CASH_USE_RETURN' => l10n.returnUseReturn,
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

  Future<({String code, String? details})?> _ask(
    AppLocalizations l10n, {
    required bool isReturn,
    ReturnEligibility? eligibility,
  }) {
    var code = refundReasonCodes.first;
    final details = TextEditingController();
    return showDialog<({String code, String? details})>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => GlassDialog(
          genieAsset: GenieKind.error.path,
          title: Text(
            isReturn ? l10n.returnRequestTitle : l10n.refundRequestTitle,
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isReturn) ...[
                  Text(l10n.returnPolicyWarning),
                  const SizedBox(height: 8),
                  if (eligibility?.goodsAmount != null)
                    Text(
                      l10n.returnCashBackHint(
                        (eligibility!.goodsAmount!).toStringAsFixed(2),
                        (eligibility.deliveryFee ?? 0).toStringAsFixed(2),
                      ),
                    ),
                  const SizedBox(height: 12),
                ],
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
              child: Text(
                isReturn ? l10n.returnRequestTitle : l10n.refundSubmit,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit({
    required bool isReturn,
    ReturnEligibility? eligibility,
  }) async {
    final l10n = AppLocalizations.of(context);
    final picked = await _ask(
      l10n,
      isReturn: isReturn,
      eligibility: eligibility,
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final api = RefundRequestsApi();
      if (isReturn) {
        await api.requestCashReturn(
          orderId: widget.order.id,
          reasonCode: picked.code,
          details: picked.details,
        );
      } else {
        await api.request(
          orderId: widget.order.id,
          reasonCode: picked.code,
          details: picked.details,
        );
      }
      ref.invalidate(refundRequestForOrderProvider(widget.order.id));
      if (mounted) {
        context.showAppSnackBar(
          isReturn ? l10n.returnRequestSent : l10n.refundRequestSent,
        );
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(refundErrorText(l10n, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _latestText(AppLocalizations l10n, RefundRequest latest) {
    if (latest.isReturn) {
      return switch (latest.status) {
        'pending' => l10n.returnStatusPending,
        'approved' =>
          '${l10n.returnStatusApproved} ${(latest.cashBack ?? latest.amount).toStringAsFixed(2)}'
              '${latest.cashHanded ? ' — ${l10n.returnHanded}' : ' — ${l10n.returnAwaitingHandover}'}',
        _ =>
          '${l10n.refundStatusRejected}${(latest.reviewNote ?? '').isEmpty ? '' : ': ${latest.reviewNote}'}',
      };
    }
    return switch (latest.status) {
      'pending' => l10n.refundStatusPending,
      'approved' =>
        '${l10n.refundStatusApproved} ${(latest.approvedAmount ?? latest.amount).toStringAsFixed(2)}',
      _ =>
        '${l10n.refundStatusRejected}${(latest.reviewNote ?? '').isEmpty ? '' : ': ${latest.reviewNote}'}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final order = widget.order;
    if (order.status != OrderStatus.delivered) return const SizedBox.shrink();
    final latest = ref
        .watch(refundRequestForOrderProvider(order.id))
        .asData
        ?.value;
    final lines = <Widget>[];
    if (latest != null) {
      lines.add(
        Card(
          child: ListTile(
            leading: const Icon(Icons.currency_exchange_rounded),
            title: Text(_latestText(l10n, latest)),
          ),
        ),
      );
    }
    // Cash orders never refund to the wallet: the only path is a return
    // (724). The server verdict decides whether the button shows at all, so
    // a food/drink order shows an explanation instead of a dead button.
    if (order.paymentMethod == 'cash') {
      final eligibility = ref
          .watch(cashReturnEligibilityProvider(order.id))
          .asData
          ?.value;
      if (eligibility != null && latest == null) {
        if (eligibility.eligible) {
          lines.add(
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _submit(isReturn: true, eligibility: eligibility),
              icon: const Icon(Icons.keyboard_return_rounded),
              label: Text(l10n.returnRequestTitle),
            ),
          );
        } else if (eligibility.code == 'FOOD_OR_DRINK') {
          lines.add(
            Card(
              child: ListTile(
                leading: const Icon(Icons.no_food_rounded),
                title: Text(l10n.returnFoodNotAllowed),
              ),
            ),
          );
        }
      } else if (eligibility == null) {
        // Still loading the verdict: the latest-request card above (if any)
        // already shows; the button appears once the server answers.
      }
    } else if (canRequestRefund(order, latest)) {
      lines.add(
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _submit(isReturn: false),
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
