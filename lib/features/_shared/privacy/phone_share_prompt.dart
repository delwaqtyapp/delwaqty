import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/settings/data/phone_sharing_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Which side of an order the prompt speaks to.
enum PhoneShareAudience { customer, captain }

/// Whether an order is still live enough to offer number sharing. A finished
/// order must never write a sharing answer, so callers gate on this.
bool orderNumberShareIsLive(String? status) =>
    status != null &&
    status != 'delivered' &&
    status != 'completed' &&
    status != 'cancelled';

/// One-tap offer to share the member's number with the other side of an order.
///
/// Shown while the order is live, only when nothing is shared yet: the
/// standing preference is off and this order has no answer. "Not now" records
/// the decline for this order, so the offer does not come back on every
/// visit. Both sides get the same choice: the customer offers their number to
/// the captain, the captain offers theirs to the customer.
class PhoneSharePrompt extends ConsumerStatefulWidget {
  const PhoneSharePrompt({
    super.key,
    required this.orderId,
    this.audience = PhoneShareAudience.customer,
  });

  final String orderId;
  final PhoneShareAudience audience;

  @override
  ConsumerState<PhoneSharePrompt> createState() => _PhoneSharePromptState();
}

class _PhoneSharePromptState extends ConsumerState<PhoneSharePrompt> {
  bool _saving = false;

  bool get _forCaptain => widget.audience == PhoneShareAudience.captain;

  Future<void> _answer(OrderShareChoice choice) async {
    if (_saving) return;
    setState(() => _saving = true);
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(phoneSharingRepositoryProvider)
          .setOrderChoice(widget.orderId, choice);
      ref.invalidate(orderShareChoiceProvider(widget.orderId));
      if (!mounted) return;
      if (choice == OrderShareChoice.share) {
        context.showAppSnackBar(
          _forCaptain ? l10n.captainPhoneShareDone : l10n.phoneShareDone,
        );
      }
    } catch (_) {
      if (!mounted) return;
      context.showAppSnackBar(l10n.somethingWentWrong);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    final standingAsync = ref.watch(sharePhoneDuringOrdersProvider);
    final choiceAsync = ref.watch(orderShareChoiceProvider(widget.orderId));
    // Nothing renders until both answers are in: the prompt must not flash for
    // someone who already shares or already said no.
    if (!standingAsync.hasValue || !choiceAsync.hasValue) {
      return const SizedBox.shrink();
    }
    if (standingAsync.requireValue || choiceAsync.requireValue != null) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.phone_iphone_rounded, size: 20, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _forCaptain
                      ? l10n.captainPhoneShareTitle
                      : l10n.phoneShareTitle,
                  style: context.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _forCaptain ? l10n.captainPhoneShareBody : l10n.phoneShareBody,
            style: context.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          // Both actions are words. Side by side at 360dp Arabic 2x the pair
          // needed 56dp more than the card had, and the overflow pushed the
          // WhatsApp line below off the card entirely. OverflowBar keeps them
          // on one line wherever they fit and gives each its own line when
          // they do not, so the row is unchanged at 1x.
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 8,
            overflowSpacing: 4,
            children: [
              TextButton(
                onPressed: _saving
                    ? null
                    : () => _answer(OrderShareChoice.decline),
                child: Text(l10n.phoneShareNotNow),
              ),
              FilledButton(
                onPressed: _saving
                    ? null
                    : () => _answer(OrderShareChoice.share),
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.phoneShareAction),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
