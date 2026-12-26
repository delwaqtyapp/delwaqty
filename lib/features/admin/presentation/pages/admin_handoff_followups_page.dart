import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/admin/presentation/providers/admin_read_response.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';

/// One row of the owner's follow-up list: a handoff a side complained about,
/// or one that one side confirmed and the other has left alone for a day.
class HandoffFollowup {
  const HandoffFollowup({
    required this.orderId,
    required this.state,
    required this.amount,
    this.complaintReason,
    this.complaintSide,
    this.deliveredAt,
  });

  factory HandoffFollowup.fromJson(Map<String, dynamic> row) => HandoffFollowup(
    orderId: row['order_id'] as String,
    state: row['state'] as String? ?? '',
    amount: (row['amount'] as num?) ?? 0,
    complaintReason: (row['complaint_reason'] as String?)?.trim(),
    complaintSide: row['complaint_side'] as String?,
    deliveredAt: DateTime.tryParse('${row['delivered_at'] ?? ''}'),
  );

  final String orderId, state;
  final num amount;
  final String? complaintReason;

  /// Which side filed the complaint: 'driver' or 'merchant', null when
  /// nobody has complained. The reason alone does not say who is
  /// reporting whom, and the two cases ask different things of the owner.
  final String? complaintSide;
  final DateTime? deliveredAt;

  String get shortRef => orderId.length > 8 ? orderId.substring(0, 8) : orderId;
}

/// What the server said about a close. 1395 gives `owner_resolve_handoff`
/// a designed refusal - `OBLIGATION_OPEN` while the order still has an open
/// goods obligation - and it carries the sentence the owner should read. A
/// bool here would throw that sentence away and show a broken button.
class HandoffResolveResult {
  const HandoffResolveResult({
    required this.ok,
    this.code,
    this.messageAr,
    this.messageEn,
  });

  final bool ok;
  final String? code, messageAr, messageEn;

  String? messageFor(String languageCode) => languageCode == 'ar'
      ? (messageAr ?? messageEn)
      : (messageEn ?? messageAr);
}

typedef HandoffFollowupCall = Future<dynamic> Function(
  String name,
  Map<String, dynamic> params,
);

/// The two owner calls this screen makes, behind one seam.
///
/// The list is 533's `admin_list_handoff_followups` and the close is
/// `owner_resolve_handoff`; both are owner-only server-side, so the screen
/// never decides who may see what. The seam exists so a test can drive the
/// screen without a Supabase client.
class HandoffFollowupsApi {
  HandoffFollowupsApi({HandoffFollowupCall? call})
    : _call = call ?? _supabaseCall;

  final HandoffFollowupCall _call;

  static Future<dynamic> _supabaseCall(
    String name,
    Map<String, dynamic> params,
  ) => Supabase.instance.client.rpc(name, params: params);

  /// 1395's sweep announces this list; the function is what defines it.
  Future<List<HandoffFollowup>> list() async {
    final res = await _call('admin_list_handoff_followups', {'p_limit': 200});
    if (res is! Map) {
      throw const FormatException(
        'The server returned an invalid follow-up response.',
      );
    }
    final body = Map<String, dynamic>.from(res);
    final rawItems = body['items'];
    if (body['ok'] != true || rawItems is! List) {
      throw const FormatException('The server refused the follow-up request.');
    }
    return rawItems
        .map(
          (e) => HandoffFollowup.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(growable: false);
  }

  /// False when the server refused, which means someone closed it first:
  /// `owner_resolve_handoff` answers `ok: false, code: INVALID_STATE` rather
  /// than pretending.
  Future<HandoffResolveResult> resolve(String orderId, String notes) async {
    final res = await _call('owner_resolve_handoff', {
      'p_order_id': orderId,
      'p_notes': notes,
    });
    final body = res is Map ? Map<String, dynamic>.from(res) : const {};
    return HandoffResolveResult(
      ok: body['ok'] == true,
      code: body['code'] as String?,
      messageAr: body['message_ar'] as String?,
      messageEn: body['message_en'] as String?,
    );
  }
}

final handoffFollowupsApiProvider = Provider<HandoffFollowupsApi>(
  (ref) => HandoffFollowupsApi(),
);

final handoffFollowupsProvider =
    FutureProvider.autoDispose<List<HandoffFollowup>>((ref) async {
      return ref.watch(handoffFollowupsApiProvider).list();
    }, retry: retryUnlessRefused);

/// The server's state names are ours, not the owner's. He reads a sentence.
/// Who complained, as a sentence. Null when there is no complaint to
/// attribute - and for a side the server has not named yet, where
/// guessing would blame the wrong party.
String? handoffComplaintSideLabel(AppLocalizations l10n, String? side) =>
    switch (side) {
      'driver' => l10n.handoffComplaintFromDriver,
      'merchant' => l10n.handoffComplaintFromMerchant,
      _ => null,
    };

String handoffStateLabel(AppLocalizations l10n, String state) =>
    switch (state) {
      'pending' => l10n.handoffStatePending,
      'merchant_confirmed' => l10n.handoffStateMerchantConfirmed,
      'driver_confirmed' => l10n.handoffStateDriverConfirmed,
      'both_confirmed' => l10n.handoffStateBothConfirmed,
      'resolved' => l10n.handoffStateResolved,
      'complaint' => l10n.handoffStateComplaint,
      // An unknown state is shown as it came rather than guessed at.
      _ => state,
    };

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
      final result = await ref
          .read(handoffFollowupsApiProvider)
          .resolve(row.orderId, notes);
      if (!mounted) return;
      if (!result.ok && result.code == 'OBLIGATION_OPEN') {
        // Not a failure and not a closed row: the server is telling the owner
        // the order of operations, in its own words. The row stays, the list
        // stays, and nothing is retried - retrying the same call would get the
        // same refusal and teach him nothing.
        final said = result.messageFor(
          Localizations.localeOf(context).languageCode,
        );
        // A refusal with no sentence still has to say something: silence here
        // reads as a dead button on the one screen whose whole job is to
        // explain why the close did not happen.
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.handoffFollowupResolve),
            content: Text(
              said != null && said.isNotEmpty ? said : l10n.tryAgain,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(l10n.confirm),
              ),
            ],
          ),
        );
        return;
      }
      // Any other refusal is not a closed row either: it usually means another
      // admin got there first, and claiming the close would be a lie on screen.
      context.showAppSnackBar(
        result.ok ? l10n.handoffFollowupResolved : l10n.tryAgain,
      );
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
        error: (e, _) => AppEmptyState(
          icon: Icons.error_outline,
          title: l10n.error,
          message: appErrorText(context, e),
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(handoffFollowupsProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return AppEmptyState(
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
                final complaintSideLabel = handoffComplaintSideLabel(
                  l10n,
                  row.complaintSide,
                );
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
                        // The figure and the sentence go on separate lines:
                        // an amount and an Arabic sentence on one line put the
                        // currency marker on the wrong side of the number.
                        Text(
                          isolateLtr(
                            l10n.amountWithCurrency(
                              row.amount.toStringAsFixed(2),
                              l10n.currencySymbol,
                            ),
                          ),
                        ),
                        Text(handoffStateLabel(l10n, row.state)),
                        if (complaintSideLabel != null) ...[
                          const SizedBox(height: 6),
                          Text(complaintSideLabel),
                        ],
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
