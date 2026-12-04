import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/customer/commerce/data/refund_requests_api.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/refund_request_section.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// Admin queue for customer refund requests. Approving a wallet refund
/// credits the customer's wallet (admin_review_refund); approving a cash
/// return (724) records the cash back instead - no wallet credit, the admin
/// then confirms the cash handover. The server enforces the review_refund
/// permission, so a non-reviewer only sees the error.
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
      // Pending requests plus approved returns still waiting for the cash
      // handover (724): the confirm-handed button lives on those rows.
      final pending = await _api.adminList();
      final approved = await _api.adminList(status: 'approved');
      if (mounted) {
        setState(() {
          _rows = [...pending, ...approved];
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
    if ((row['kind'] as String? ?? 'refund') == 'return') {
      await _approveReturn(row);
      return;
    }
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

  /// Approve a cash return (724): the admin confirms the goods are in good
  /// condition and enters the return delivery fee the customer bears. The
  /// cash back is goods minus that fee; the original delivery is never
  /// refunded.
  Future<void> _approveReturn(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    var conditionOk = false;
    final fee = TextEditingController(
      text: ((row['delivery_fee'] as num?) ?? 0).toStringAsFixed(0),
    );
    final picked = await showDialog<(bool, num?)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(l10n.approve),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${l10n.adminReturnApproveBody} '
                '${(row['goods_amount'] as num? ?? row['amount'] as num).toStringAsFixed(2)}',
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: conditionOk,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.adminReturnCondition),
                onChanged: (v) => setLocal(() => conditionOk = v ?? false),
              ),
              TextField(
                controller: fee,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(hintText: l10n.adminReturnFeeHint),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(ctx)
                      .pop((conditionOk, num.tryParse(fee.text.trim()))),
              child: Text(l10n.approve),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (!picked.$1) {
      context.showAppSnackBar(l10n.adminReturnConditionRequired, isError: true);
      return;
    }
    if (picked.$2 == null || picked.$2! < 0) {
      context.showAppSnackBar(l10n.adminReturnFeeRequired, isError: true);
      return;
    }
    try {
      final res = await _api.adminReviewCashReturn(
        requestId: row['id'] as String,
        approve: true,
        conditionOk: true,
        returnDeliveryFee: picked.$2,
      );
      if (!mounted) return;
      context.showAppSnackBar(
        '${l10n.adminRefundApproved} (${(res['cash_back'] as num).toStringAsFixed(2)})',
      );
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          e is RefundException
              ? '${l10n.operationFailed} (${e.code})'
              : appErrorText(context, e),
          isError: true,
        );
      }
    }
  }

  Future<void> _confirmHanded(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adminReturnConfirmHanded),
        content: Text(
          '${l10n.adminReturnApproveBody} '
          '${(row['cash_back'] as num? ?? 0).toStringAsFixed(2)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.adminReturnConfirmHanded),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _api.confirmCashHanded(requestId: row['id'] as String);
      if (!mounted) return;
      context.showAppSnackBar(l10n.adminReturnHanded);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          e is RefundException
              ? '${l10n.operationFailed} (${e.code})'
              : appErrorText(context, e),
          isError: true,
        );
      }
    }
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

  Future<void> _review(
    Map<String, dynamic> row, {
    required bool approve,
    String? note,
  }) async {
    final l10n = AppLocalizations.of(context);
    try {
      if ((row['kind'] as String? ?? 'refund') == 'return') {
        await _api.adminReviewCashReturn(
          requestId: row['id'] as String,
          approve: approve,
          note: note,
        );
      } else {
        await _api.adminReview(
          requestId: row['id'] as String,
          approve: approve,
          note: note,
        );
      }
      if (!mounted) return;
      context.showAppSnackBar(
        approve ? l10n.adminRefundApproved : l10n.adminRefundRejected,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(
          e is RefundException
              ? '${l10n.operationFailed} (${e.code})'
              : appErrorText(context, e),
          isError: true,
        );
      }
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
                final isReturn = (r['kind'] as String? ?? 'refund') == 'return';
                final isApproved = r['status'] == 'approved';
                final handed = r['cash_handed_at'] != null;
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
                          isReturn
                              ? l10n.adminReturnKind
                              : l10n.adminRefundKind,
                        ),
                        if (isReturn &&
                            (r['goods_amount'] as num?) != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            '${l10n.adminReturnApproveBody} '
                            '${(r['cash_back'] as num? ?? r['goods_amount'] as num).toStringAsFixed(2)}',
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          refundReasonLabel(l10n, r['reason_code'] as String),
                        ),
                        if (details.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(details),
                        ],
                        const SizedBox(height: 12),
                        if (r['status'] != 'pending')
                          if (isReturn && isApproved && !handed)
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton(
                                    onPressed: () => _confirmHanded(r),
                                    child: Text(l10n.adminReturnConfirmHanded),
                                  ),
                                ),
                              ],
                            )
                          else
                            Text(
                              isApproved
                                  ? l10n.adminRefundApproved
                                  : l10n.adminRefundRejected,
                            )
                        else
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _approve(r),
                                  child: Text(l10n.approve),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _reject(r),
                                  child: Text(l10n.reject),
                                ),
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
