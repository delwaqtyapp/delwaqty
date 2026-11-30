import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/features/admin/support_chat/data/order_chat_api.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/order_chat_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Customer-only row on an order chat: rate (1-5 + comment) and report a
/// problem (category + note). The customer can never close a chat; closing
/// is the merchant's/driver's button, or the server rules.
class OrderChatCustomerActions extends ConsumerWidget {
  const OrderChatCustomerActions({super.key, required this.roomId});
  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 0),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ActionChip(
              key: const ValueKey('orderChatRate'),
              avatar: const Icon(Icons.star_rounded, size: 18),
              label: Text(l10n.orderChatRate),
              onPressed: () => _rate(context, ref),
            ),
            ActionChip(
              key: const ValueKey('orderChatComplain'),
              avatar: const Icon(Icons.flag_outlined, size: 18),
              label: Text(l10n.orderChatComplain),
              onPressed: () => _complain(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _rate(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<(int, String?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _RateSheet(),
    );
    if (result == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(orderChatApiProvider)
          .rate(roomId, result.$1, comment: result.$2);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.orderChatRatedThanks)),
      );
    } catch (e) {
      if (context.mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(orderChatErrorText(context, e))),
        );
      }
    }
  }

  Future<void> _complain(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<(String, String?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ComplainSheet(),
    );
    if (result == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(orderChatApiProvider)
          .complain(roomId, result.$1, description: result.$2);
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.orderChatComplainSent)),
      );
    } catch (e) {
      if (context.mounted) {
        messenger.showTrackedSnackBar(
          SnackBar(content: Text(orderChatErrorText(context, e))),
        );
      }
    }
  }
}

class _RateSheet extends StatefulWidget {
  const _RateSheet();
  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  int _stars = 0;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.orderChatRate,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    iconSize: 38,
                    tooltip: '$i',
                    onPressed: () => setState(() => _stars = i),
                    icon: Icon(
                      i <= _stars
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: Colors.amber.shade700,
                    ),
                  ),
              ],
            ),
            TextField(
              controller: _comment,
              maxLength: 1000,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                hintText: l10n.addFeedback,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _stars < 1
                  ? null
                  : () {
                      final c = _comment.text.trim();
                      Navigator.of(context).pop((_stars, c.isEmpty ? null : c));
                    },
              child: Text(l10n.submit),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComplainSheet extends StatefulWidget {
  const _ComplainSheet();
  @override
  State<_ComplainSheet> createState() => _ComplainSheetState();
}

class _ComplainSheetState extends State<_ComplainSheet> {
  String? _category;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final labels = {
      'chat_conduct': l10n.orderChatCategoryConduct,
      'not_as_expected': l10n.orderChatCategoryNotAsExpected,
    };
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.orderChatComplain,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            for (final c in orderChatComplaintCategories)
              ListTile(
                key: ValueKey('complaint_$c'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _category == c
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(labels[c]!),
                onTap: () => setState(() => _category = c),
              ),
            TextField(
              controller: _note,
              maxLength: 2000,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                hintText: l10n.addFeedback,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _category == null
                  ? null
                  : () {
                      final n = _note.text.trim();
                      Navigator.of(context)
                          .pop((_category!, n.isEmpty ? null : n));
                    },
              child: Text(l10n.submit),
            ),
          ],
        ),
      ),
    );
  }
}
