import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/admin/financial/presentation/widgets/admin_action_buttons.dart';
import 'package:delwaqty/features/admin/financial/presentation/widgets/admin_money_status_chip.dart';
import 'package:delwaqty/features/admin/financial/presentation/widgets/admin_reason_dialog.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/provider/merchant/data/merchant_payouts_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_payouts_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';

/// Admin queue for merchant payout requests. Approving debits the merchant
/// ledger (admin_review_payout re-checks the balance under lock). The server
/// enforces the admin scope; payout RPCs are region-scoped (610 M2) — a
/// non-owner admin only sees and approves payouts for merchants in regions
/// inside their own scope.
class AdminPayoutRequestsPage extends StatefulWidget {
  const AdminPayoutRequestsPage({super.key});

  @override
  State<AdminPayoutRequestsPage> createState() =>
      _AdminPayoutRequestsPageState();
}

class _AdminPayoutRequestsPageState extends State<AdminPayoutRequestsPage> {
  final _api = MerchantPayoutsApi();
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  Object? _error;
  String _status = 'pending';

  static const _filters = [
    'pending',
    'approved',
    'paid',
    'rejected',
    'reversed',
    'all',
  ];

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
      final rows = await _api.adminList(status: _status);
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

  String _filterLabel(AppLocalizations l10n, String status) => switch (status) {
    'approved' => l10n.approved,
    'paid' => l10n.paid,
    'rejected' => l10n.rejected,
    'reversed' => l10n.payoutStatusReversed,
    'all' => l10n.all,
    _ => l10n.pending,
  };

  Future<void> _approve(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final amount = l10n.amountWithCurrency(
      (row['amount'] as num).toStringAsFixed(2),
      l10n.currencySymbol,
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
        title: Text(l10n.approve),
        content: Text('${l10n.adminPayoutApproveBody} $amount'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.onPrimary,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.approve,
              style: TextStyle(color: Theme.of(ctx).colorScheme.onPrimary),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _review(row, approve: true);
  }

  Future<void> _reject(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AdminReasonDialog(
        title: l10n.reject,
        hint: l10n.adminRefundRejectHint,
        confirmLabel: l10n.reject,
        cancelLabel: l10n.cancel,
      ),
    );
    if (text == null || !mounted) return;
    if (text.isEmpty) {
      context.showAppSnackBar(l10n.adminRefundNoteRequired, isError: true);
      return;
    }
    await _review(row, approve: false, reason: text);
  }

  Future<void> _review(
    Map<String, dynamic> row, {
    required bool approve,
    String? reason,
  }) async {
    final l10n = AppLocalizations.of(context);
    try {
      await _api.adminReview(
        requestId: row['id'] as String,
        approve: approve,
        reason: reason,
      );
      if (!mounted) return;
      context.showAppSnackBar(
        approve ? l10n.adminPayoutApproved : l10n.adminPayoutRejected,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(payoutErrorText(l10n, e), isError: true);
      }
    }
  }

  /// 601 (M3): records that the bank transfer was sent. No ledger change.
  Future<void> _markPaid(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final amount = l10n.amountWithCurrency(
      (row['amount'] as num).toStringAsFixed(2),
      l10n.currencySymbol,
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
        title: Text(l10n.adminPayoutMarkPaid),
        content: Text('${l10n.adminPayoutMarkPaidBody} $amount'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.onPrimary,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.adminPayoutMarkPaid,
              style: TextStyle(color: Theme.of(ctx).colorScheme.onPrimary),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _api.adminMarkPayoutPaid(requestId: row['id'] as String);
      if (!mounted) return;
      context.showAppSnackBar(l10n.adminPayoutMarkedPaid);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(payoutErrorText(l10n, e), isError: true);
      }
    }
  }

  /// 601 (M3): reverses an approved/paid payout and credits the amount
  /// back to the merchant ledger. A reason is required server-side.
  Future<void> _reverse(Map<String, dynamic> row) async {
    final l10n = AppLocalizations.of(context);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AdminReasonDialog(
        title: l10n.adminPayoutReverse,
        hint: l10n.adminPayoutReverseHint,
        confirmLabel: l10n.adminPayoutReverse,
        cancelLabel: l10n.cancel,
      ),
    );
    if (text == null || !mounted) return;
    if (text.isEmpty) {
      context.showAppSnackBar(l10n.adminRefundNoteRequired, isError: true);
      return;
    }
    try {
      await _api.adminReversePayout(
        requestId: row['id'] as String,
        reason: text,
      );
      if (!mounted) return;
      context.showAppSnackBar(l10n.adminPayoutReversed);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(payoutErrorText(l10n, e), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminPayoutRequests),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.xs,
            ),
            child: Row(
              children: [
                for (final s in _filters)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: Builder(
                      builder: (chipContext) => ChoiceChip(
                        label: Text(_filterLabel(l10n, s)),
                        selected: _status == s,
                        onSelected: (_) {
                          if (_status == s) return;
                          setState(() => _status = s);
                          Scrollable.ensureVisible(
                            chipContext,
                            alignment: 0.5,
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOut,
                          );
                          _load();
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? AdminErrorState(
                    message: _error is PayoutException
                        ? payoutErrorText(l10n, _error!)
                        : appErrorText(context, _error),
                    onRetry: _load,
                  )
                : _rows.isEmpty
                ? PremiumEmptyState(
                    art: GenieKind.emptyWallet,
                    icon: Icons.check_circle_outline_rounded,
                    title: _status == 'pending'
                        ? l10n.adminPayoutNone
                        : _filterLabel(l10n, _status),
                    message: l10n.allCaughtUp,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    itemCount: _rows.length + 1,
                    itemBuilder: (context, i) {
                      if (i == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: GlassCard(
                            borderRadius: AppSpacing.radiusCard,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    l10n.adminPayoutManualNote,
                                    style: AppTextStyles.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final r = _rows[i - 1];
                      final status = r['status'] as String? ?? 'pending';
                      final reason = r['rejection_reason'] as String?;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: GlassCard(
                          borderRadius: AppSpacing.radiusCard,
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      // FSI/PDI isolates keep the Arabic name
                                      // and the amount from reordering each
                                      // other in mixed-direction (EN) layouts.
                                      '\u2068${(r['merchant_name'] as String?) ?? ''}\u2069 - \u2068${l10n.amountWithCurrency((r['amount'] as num).toStringAsFixed(2), l10n.currencySymbol)}\u2069',
                                      style: AppTextStyles.titleSmall,
                                    ),
                                  ),
                                  MoneyStatusChip(
                                    label: payoutStatusLabel(l10n, status),
                                    status: status,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                '${l10n.balance}: ${l10n.amountWithCurrency((r['merchant_balance'] as num).toStringAsFixed(2), l10n.currencySymbol)}',
                                style: AppTextStyles.bodyMedium,
                              ),
                              if (reason != null && reason.isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  reason,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: cs.error,
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              if (status == 'pending')
                                AdminActionButtons(
                                  buttons: [
                                    OutlinedButton(
                                      onPressed: () => _approve(r),
                                      child: adminActionLabel(l10n.approve),
                                    ),
                                    OutlinedButton(
                                      onPressed: () => _reject(r),
                                      child: adminActionLabel(l10n.reject),
                                    ),
                                  ],
                                )
                              else if (status == 'approved')
                                AdminActionButtons(
                                  buttons: [
                                    FilledButton(
                                      onPressed: () => _markPaid(r),
                                      child: adminActionLabel(
                                        l10n.adminPayoutMarkPaid,
                                      ),
                                    ),
                                    OutlinedButton(
                                      onPressed: () => _reverse(r),
                                      child: adminActionLabel(
                                        l10n.adminPayoutReverse,
                                      ),
                                    ),
                                  ],
                                )
                              else if (status == 'paid')
                                AdminActionButtons(
                                  buttons: [
                                    OutlinedButton(
                                      onPressed: () => _reverse(r),
                                      child: adminActionLabel(
                                        l10n.adminPayoutReverse,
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
          ),
        ],
      ),
    );
  }
}
