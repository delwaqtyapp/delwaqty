import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/settings/data/phone_sharing_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// One-tap offer to share the member's number with the captain for this order.
///
/// Shown while the captain is on the way, only when nothing is shared yet:
/// the standing preference is off and this order has no grant. "Not now"
/// hides it for this order without writing anything.
class PhoneSharePrompt extends ConsumerStatefulWidget {
  const PhoneSharePrompt({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<PhoneSharePrompt> createState() => _PhoneSharePromptState();
}

class _PhoneSharePromptState extends ConsumerState<PhoneSharePrompt> {
  bool _dismissed = false;
  bool _saving = false;

  Future<void> _share() async {
    if (_saving) return;
    setState(() => _saving = true);
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(phoneSharingRepositoryProvider)
          .grantForOrder(widget.orderId);
      ref.invalidate(orderNumberGrantProvider(widget.orderId));
      if (!mounted) return;
      context.showAppSnackBar(l10n.phoneShareDone);
    } catch (_) {
      if (!mounted) return;
      context.showAppSnackBar(l10n.somethingWentWrong);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    final standing = ref.watch(sharePhoneDuringOrdersProvider).value ?? false;
    final granted =
        ref.watch(orderNumberGrantProvider(widget.orderId)).value ?? false;
    if (standing || granted) return const SizedBox.shrink();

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
                  l10n.phoneShareTitle,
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
            l10n.phoneShareBody,
            style: context.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              TextButton(
                onPressed: _saving ? null : () => setState(() => _dismissed = true),
                child: Text(l10n.phoneShareNotNow),
              ),
              const Spacer(),
              FilledButton(
                onPressed: _saving ? null : _share,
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
