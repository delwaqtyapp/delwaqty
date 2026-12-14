import 'package:flutter/material.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/features/provider/financial/domain/entities/merchant_penalty.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Localized (label, color) for a merchant-penalty state code.
(String, Color) merchantPenaltyStateStyle(AppLocalizations l10n, String state) {
  switch (state) {
    case 'pending_ack':
      return (l10n.mpStatePendingAck, AppColors.warningLight);
    case 'disputed':
      return (l10n.mpStateDisputed, AppColors.brandPurple);
    case 'escalated':
      return (l10n.mpStateEscalated, AppColors.errorLight);
    case 'outstanding':
      return (l10n.mpStateOutstanding, AppColors.warningLight);
    case 'executed':
      return (l10n.mpStateExecuted, AppColors.successLight);
    case 'collected':
      return (l10n.mpStateCollected, AppColors.successLight);
    case 'rejected':
      return (l10n.mpStateRejected, AppColors.errorLight);
    case 'waived':
      return (l10n.mpStateWaived, AppColors.successLight);
    default:
      return (state, AppColors.warningLight);
  }
}

/// Localized sentence for an ack/object RPC machine code.
String merchantPenaltyActionMessage(AppLocalizations l10n, String code) {
  switch (code) {
    case 'EXECUTED':
    case 'ALREADY_EXECUTED':
      return l10n.mpCodeExecuted;
    case 'DISPUTED':
    case 'ALREADY_DISPUTED':
      return l10n.mpCodeDisputed;
    case 'ESCALATED_OBJECTION_RECORDED':
    case 'ALREADY_ESCALATED':
      return l10n.mpCodeEscalatedObjectionRecorded;
    case 'IN_ADMIN_REVIEW':
      return l10n.mpCodeInAdminReview;
    case 'NOT_PENDING':
      return l10n.mpCodeNotPending;
    default:
      return l10n.mpCodeGenericError;
  }
}

String _formatDateTime(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}

/// One fine on the merchant surface: state, amount, the ack deadline
/// countdown while `pending_ack`, and the confirm/object decisions.
///
/// [now] is injectable so the remaining-time text is testable without a
/// wall clock. [onAck]/[onObject] return the server result; the card
/// shows its localized sentence and lets the page refresh the list.
class MerchantPenaltyCard extends StatefulWidget {
  const MerchantPenaltyCard({
    super.key,
    required this.penalty,
    required this.onAck,
    required this.onObject,
    this.now,
  });

  final MerchantPenalty penalty;
  final Future<MerchantPenaltyActionResult> Function(MerchantPenalty penalty)
  onAck;
  final Future<MerchantPenaltyActionResult> Function(
    MerchantPenalty penalty,
    String note,
  )
  onObject;
  final DateTime? now;

  @override
  State<MerchantPenaltyCard> createState() => _MerchantPenaltyCardState();
}

class _MerchantPenaltyCardState extends State<MerchantPenaltyCard> {
  bool _busy = false;

  Future<void> _run(
    Future<MerchantPenaltyActionResult> Function() action,
  ) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final result = await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(merchantPenaltyActionMessage(l10n, result.code)),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(l10n.mpCodeGenericError)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmAck() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.mpAckConfirmTitle),
        content: Text(l10n.mpAckConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.mpAckButton),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _run(() => widget.onAck(widget.penalty));
    }
  }

  Future<void> _object() async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => const _ObjectionDialog(),
    );
    if (note != null) {
      await _run(() => widget.onObject(widget.penalty, note));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final penalty = widget.penalty;
    final (stateLabel, stateColor) = merchantPenaltyStateStyle(
      l10n,
      penalty.state,
    );
    final remaining = penalty.remainingAckTime(widget.now ?? DateTime.now());

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.mpOrderLabel(penalty.orderId),
                    style: AppTextStyles.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: stateColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    stateLabel,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: stateColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              l10n.amountWithCurrency(
                formatMoney(penalty.amount, currency: penalty.currency),
                penalty.currency,
              ),
              style: AppTextStyles.price,
            ),
            const SizedBox(height: 6),
            Text(
              '${l10n.mpRecordedAt}: ${_formatDateTime(penalty.createdAt)}',
              style: AppTextStyles.bodySmall,
            ),
            if (penalty.reason != null && penalty.reason!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '${l10n.mpReasonLabel}: ${penalty.reason}',
                style: AppTextStyles.bodySmall,
              ),
            ],
            if (penalty.isPendingAck && remaining != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.timer_outlined,
                    size: 18,
                    color: remaining.isNegative
                        ? AppColors.errorLight
                        : AppColors.warningLight,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      remaining.isNegative
                          ? l10n.mpDeadlinePassed
                          : l10n.mpDeadlineRemaining(
                              remaining.inHours,
                              remaining.inMinutes % 60,
                            ),
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        color: remaining.isNegative
                            ? AppColors.errorLight
                            : AppColors.warningLight,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (penalty.isPendingAck) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _confirmAck,
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      label: Text(l10n.mpAckButton),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _object,
                      icon: const Icon(Icons.gavel_outlined),
                      label: Text(l10n.mpObjectButton),
                    ),
                  ),
                ],
              ),
            ],
            // After escalation the decision is the admin's, but the
            // merchant's objection is still recorded on the row being
            // decided (1384) - the objection action stays reachable;
            // acknowledgement does not.
            if (penalty.state == 'escalated') ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _object,
                  icon: const Icon(Icons.gavel_outlined),
                  label: Text(l10n.mpObjectButton),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The objection note dialog. It owns its [TextEditingController] so the
/// controller is disposed with the dialog's State - after the route is
/// gone - never while the exit animation still rebuilds the field.
class _ObjectionDialog extends StatefulWidget {
  const _ObjectionDialog();

  @override
  State<_ObjectionDialog> createState() => _ObjectionDialogState();
}

class _ObjectionDialogState extends State<_ObjectionDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.mpObjectTitle),
      content: TextField(
        controller: _controller,
        maxLines: 3,
        decoration: InputDecoration(hintText: l10n.mpObjectNoteHint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.mpObjectSubmit),
        ),
      ],
    );
  }
}
