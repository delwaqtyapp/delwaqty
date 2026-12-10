import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/customer/commerce/data/refund_requests_api.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/refund_request_section.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// What the queue may offer on one row.
///
/// A customer's request: approve or reject, exactly as before.
/// An obligation the platform filed: withdraw it (asking, with a reason), or - once
/// someone has asked - confirm that withdrawal, unless the person looking is the
/// person who asked. Never reject, and never approve: approval would credit a wallet
/// that no longer accepts customer credits.
enum AdminRefundAction { approve, reject, withdraw, confirmWithdraw }

List<AdminRefundAction> adminRefundActions(
  Map<String, dynamic> row,
  String? currentUserId,
) {
  final platformFiled = row['platform_filed'];
  // Fail closed. Only an explicit `false` says "this is a customer's request" and
  // unlocks reject. An absent key - the app shipping before 1005 does, and the first
  // admin to open the queue is on the old server - or a value this build does not
  // recognise means the row's kind is unknown, and a reject on an obligation erases
  // the record of a debt the platform still owes. A customer's request can wait one
  // deploy for its reject button; a debt cannot come back once the row is gone.
  // Approve stays: it either credits the customer or is refused by name, so it
  // cannot destroy anything.
  if (platformFiled == false) {
    return const [AdminRefundAction.approve, AdminRefundAction.reject];
  }
  if (platformFiled != true) return const [AdminRefundAction.approve];
  final askedBy = row['cancel_requested_by'] as String?;
  if (askedBy == null) return const [AdminRefundAction.withdraw];
  if (currentUserId != null && currentUserId == askedBy) {
    // The requester sees the state, not a button the server refuses.
    return const [];
  }
  return const [AdminRefundAction.confirmWithdraw];
}

/// The new refusals 1005 can answer with, in words an admin can act on.
String? adminRefundRefusal(AppLocalizations l10n, String code) =>
    switch (code) {
      'PLATFORM_OBLIGATION_NOT_REJECTABLE' => l10n.adminRefundNotRejectable,
      'SECOND_APPROVER_REQUIRED' => l10n.adminRefundSecondApprover,
      'CANCEL_NOT_REQUESTED' => l10n.adminRefundNotRequested,
      'NOT_AN_OBLIGATION' => l10n.adminRefundNotAnObligation,
      _ => null,
    };

/// Admin queue for refunds. Two kinds of row arrive here and they are not the same
/// thing: a request the customer filed, which is approved or rejected, and an
/// obligation the platform filed itself (977, 978), which is settled in cash or
/// withdrawn. 1005: an obligation is never rejected - rejecting one would take the
/// record of a debt out of the live set and tell a customer his request was
/// rejected when he never made one - and withdrawing one takes two people.
///
/// The server enforces all of it; this screen only declines to offer a button the
/// server would refuse. `platform_filed` comes from admin_list_refund_requests.
class AdminRefundRequestsPage extends StatefulWidget {
  const AdminRefundRequestsPage({super.key});

  @override
  State<AdminRefundRequestsPage> createState() =>
      _AdminRefundRequestsPageState();
}

class _AdminRefundRequestsPageState extends State<AdminRefundRequestsPage> {
  final _api = RefundRequestsApi();
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _api.adminList();
      if (mounted) {
        setState(() {
          _rows = rows;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _approve(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final amount = (row['amount'] as num).toStringAsFixed(2);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.approve),
        content: Text('${l10n.adminRefundApproveBody} $amount'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.approve),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _review(row, approve: true);
  }

  Future<void> _reject(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final note = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.reject),
        content: TextField(
          controller: note,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(hintText: l10n.adminRefundRejectHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(note.text.trim()),
            child: Text(l10n.reject),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    if (text.isEmpty) {
      context.showAppSnackBar(l10n.adminRefundNoteRequired, isError: true);
      return;
    }
    await _review(row, approve: false, note: text);
  }

  Future<void> _withdraw(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final reason = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adminRefundWithdraw),
        content: TextField(
          controller: reason,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(hintText: l10n.adminRefundWithdrawHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(reason.text.trim()),
            child: Text(l10n.adminRefundWithdrawAsk),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    if (text.length < 3) {
      context.showAppSnackBar(l10n.adminRefundNoteRequired, isError: true);
      return;
    }
    try {
      await _api.requestObligationCancel(
        requestId: row['id'] as String,
        reason: text,
      );
      if (!mounted) return;
      context.showAppSnackBar(l10n.adminRefundWithdrawAsked);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          e is RefundException
              ? (adminRefundRefusal(l10n, e.code) ??
                    '${l10n.operationFailed} (${e.code})')
              : appErrorText(context, e),
          isError: true,
        );
      }
      // A lost reply must not leave the queue showing what it showed before the
      // action. The call may have landed on the server, and the next admin
      // decides from what is on screen - so reload on failure too, not only on
      // success. _load() keeps the rows it already has until the new ones arrive.
      if (mounted) await _load();
    }
  }

  Future<void> _confirmWithdraw(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    try {
      await _api.confirmObligationCancel(requestId: row['id'] as String);
      if (!mounted) return;
      context.showAppSnackBar(l10n.adminRefundWithdrawDone);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          e is RefundException
              ? (adminRefundRefusal(l10n, e.code) ??
                    '${l10n.operationFailed} (${e.code})')
              : appErrorText(context, e),
          isError: true,
        );
      }
      // A lost reply must not leave the queue showing what it showed before the
      // action. The call may have landed on the server, and the next admin
      // decides from what is on screen - so reload on failure too, not only on
      // success. _load() keeps the rows it already has until the new ones arrive.
      if (mounted) await _load();
    }
  }

  Future<void> _review(
    Map<String, dynamic> row, {
    required bool approve,
    String? note,
  }) async {
    final l10n = AppLocalizations.of(context);
    try {
      await _api.adminReview(
        requestId: row['id'] as String,
        approve: approve,
        note: note,
      );
      if (!mounted) return;
      context.showAppSnackBar(
        approve ? l10n.adminRefundApproved : l10n.adminRefundRejected,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          e is RefundException
              ? (adminRefundRefusal(l10n, e.code) ??
                    '${l10n.operationFailed} (${e.code})')
              : appErrorText(context, e),
          isError: true,
        );
      }
      // A lost reply must not leave the queue showing what it showed before the
      // action. The call may have landed on the server, and the next admin
      // decides from what is on screen - so reload on failure too, not only on
      // success. _load() keeps the rows it already has until the new ones arrive.
      if (mounted) await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminRefundRequests),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? AdminErrorState(
              message: _error is RefundException
                  ? l10n.operationFailed
                  : appErrorText(context, _error),
              onRetry: _load,
            )
          : _rows.isEmpty
          ? PremiumEmptyState(
              art: GenieKind.emptyWallet,
              icon: Icons.check_circle_outline_rounded,
              title: l10n.adminRefundNone,
              message: l10n.allCaughtUp,
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _rows.length,
              itemBuilder: (context, i) {
                final r = _rows[i];
                final details = (r['details'] as String?) ?? '';
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${(r['merchant_name'] as String?) ?? ''} - ${(r['amount'] as num).toStringAsFixed(2)} / ${(r['order_total'] as num).toStringAsFixed(2)}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          refundReasonLabel(l10n, r['reason_code'] as String),
                        ),
                        if (details.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(details),
                        ],
                        if (r['platform_filed'] == true) ...[
                          const SizedBox(height: 8),
                          Text(
                            l10n.adminRefundPlatformRow,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (r['cancel_requested_by'] != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              l10n.adminRefundWithdrawPending,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (((r['cancel_reason'] as String?) ?? '')
                                .isNotEmpty)
                              Text(
                                r['cancel_reason'] as String,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final action in adminRefundActions(
                              r,
                              _api.currentUserId,
                            ))
                              OutlinedButton(
                                onPressed: switch (action) {
                                  AdminRefundAction.approve => () => _approve(
                                    r,
                                  ),
                                  AdminRefundAction.reject => () => _reject(r),
                                  AdminRefundAction.withdraw => () => _withdraw(
                                    r,
                                  ),
                                  AdminRefundAction.confirmWithdraw =>
                                    () => _confirmWithdraw(r),
                                },
                                child: Text(switch (action) {
                                  AdminRefundAction.approve => l10n.approve,
                                  AdminRefundAction.reject => l10n.reject,
                                  AdminRefundAction.withdraw =>
                                    l10n.adminRefundWithdraw,
                                  AdminRefundAction.confirmWithdraw =>
                                    l10n.adminRefundWithdrawConfirm,
                                }),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
