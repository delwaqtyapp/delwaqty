import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// One row of the owner's follow-up list: a handoff a side complained about,
/// or one that one side confirmed and the other has left alone for a day.
class HandoffFollowup {
  const HandoffFollowup({
    required this.orderId,
    required this.state,
    required this.amount,
    this.complaintReason,
    this.deliveredAt,
  });

  factory HandoffFollowup.fromJson(Map<String, dynamic> row) => HandoffFollowup(
    orderId: row['order_id'] as String,
    state: row['state'] as String? ?? '',
    amount: (row['amount'] as num?) ?? 0,
    complaintReason: (row['complaint_reason'] as String?)?.trim(),
    deliveredAt: DateTime.tryParse('${row['delivered_at'] ?? ''}'),
  );

  final String orderId, state;
  final num amount;
  final String? complaintReason;
  final DateTime? deliveredAt;

  String get shortRef => orderId.length > 8 ? orderId.substring(0, 8) : orderId;
}

/// The owner's list, straight from 533's `admin_list_handoff_followups`.
///
/// 1122's sweep announces this list to the owner; before this screen the
/// notice had no destination, so the owner was told to look at something the
/// app could not show him. The function is the source of what belongs on it -
/// the app does not re-derive the rule, because a screen that disagrees with
/// the notice sends him to the wrong rows.
final handoffFollowupsProvider =
    FutureProvider.autoDispose<List<HandoffFollowup>>((ref) async {
      final res = await Supabase.instance.client.rpc(
        'admin_list_handoff_followups',
        params: {'p_limit': 200},
      );
      final body = Map<String, dynamic>.from(res as Map);
      final items = (body['items'] as List?) ?? const [];
      return items
          .map(
            (e) => HandoffFollowup.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(growable: false);
    });

class AdminHandoffFollowupsPage extends ConsumerStatefulWidget {
  const AdminHandoffFollowupsPage({super.key});

  @override
  ConsumerState<AdminHandoffFollowupsPage> createState() =>
      _AdminHandoffFollowupsPageState();
}

class _AdminHandoffFollowupsPageState
    extends ConsumerState<AdminHandoffFollowupsPage> {
  bool _busy = false;

  Future<void> _resolve(HandoffFollowup row) async {
    final l10n = AppLocalizations.of(context);
    final notes = await showDialog<String>(
      context: context,
      builder: (_) => _ResolveDialog(row: row),
    );
    if (notes == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await Supabase.instance.client.rpc(
        'owner_resolve_handoff',
        params: {'p_order_id': row.orderId, 'p_notes': notes},
      );
      final body = res is Map ? Map<String, dynamic>.from(res) : const {};
      if (body['ok'] != true) {
        // INVALID_STATE means someone else closed it first; say so instead of
        // claiming a close that did not happen.
        if (mounted) context.showAppSnackBar(l10n.tryAgain);
        ref.invalidate(handoffFollowupsProvider);
        return;
      }
      if (mounted) context.showAppSnackBar(l10n.handoffFollowupResolved);
      ref.invalidate(handoffFollowupsProvider);
    } catch (e) {
      if (mounted) context.showAppSnackBar(appErrorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rows = ref.watch(handoffFollowupsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminHandoffFollowups)),
      body: rows.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => PremiumEmptyState(
          icon: Icons.error_outline,
          title: l10n.error,
          message: appErrorText(context, e),
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(handoffFollowupsProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return PremiumEmptyState(
              icon: Icons.handshake_outlined,
              title: l10n.handoffFollowupsEmpty,
              message: l10n.handoffFollowupsEmptyBody,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(handoffFollowupsProvider),
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final row = items[index];
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${l10n.handoffFollowupOrder} ${row.shortRef}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text('${row.amount} · ${row.state}'),
                        if (row.complaintReason != null &&
                            row.complaintReason!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(row.complaintReason!),
                        ],
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: _busy ? null : () => _resolve(row),
                            child: Text(l10n.handoffFollowupResolve),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _ResolveDialog extends StatefulWidget {
  const _ResolveDialog({required this.row});

  final HandoffFollowup row;

  @override
  State<_ResolveDialog> createState() => _ResolveDialogState();
}

class _ResolveDialogState extends State<_ResolveDialog> {
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.handoffFollowupResolve),
      content: TextField(
        controller: _notes,
        maxLength: 300,
        decoration: InputDecoration(hintText: l10n.handoffFollowupResolveHint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_notes.text.trim()),
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}
