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

/// Admin queue for driver withdrawal requests (601 H1 + 605 list RPC).
///
/// Approving only authorizes the transfer: the amount was already held
/// from the driver's balance when the request was created (423), and
/// rejecting returns the held amount. Marking paid only records that the
/// bank transfer was sent. Every action shows the RPC result or its error
/// — never an unconditional success message.
class AdminWithdrawalRequestsPage extends StatefulWidget {
  const AdminWithdrawalRequestsPage({super.key});

  @override
  State<AdminWithdrawalRequestsPage> createState() =>
      _AdminWithdrawalRequestsPageState();
}

class _AdminWithdrawalRequestsPageState
    extends State<AdminWithdrawalRequestsPage> {
  final _api = MerchantPayoutsApi();
  List<WithdrawalRequest> _rows = [];
  bool _loading = true;
  bool _busy = false;
  Object? _error;
  String _status = 'pending';

  static const _filters = ['pending', 'approved', 'paid', 'rejected', 'all'];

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
      final rows = await _api.adminListWithdrawals(status: _status);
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
    'all' => l10n.all,
    _ => l10n.pending,
  };

  Future<void> _approve(WithdrawalRequest row) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
        title: Text(l10n.approve),
        content: Text(
          '${l10n.adminWithdrawalApproveBody} ${l10n.amountWithCurrency(row.amount.toStringAsFixed(2), l10n.currencySymbol)}',
        ),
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

  Future<void> _reject(WithdrawalRequest row) async {
    final l10n = AppLocalizations.of(context);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AdminReasonDialog(
        title: l10n.reject,
        hint: l10n.adminWithdrawalRejectHint,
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
    WithdrawalRequest row, {
    required bool approve,
    String? reason,
  }) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await _api.adminReviewWithdrawal(
        requestId: row.id,
        approve: approve,
        reason: reason,
      );
      if (!mounted) return;
      context.showAppSnackBar(
        approve ? l10n.adminWithdrawalApproved : l10n.adminWithdrawalRejected,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(payoutErrorText(l10n, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markPaid(WithdrawalRequest row) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
        title: Text(l10n.adminWithdrawalMarkPaid),
        content: Text(
          '${l10n.adminWithdrawalMarkPaidBody} ${l10n.amountWithCurrency(row.amount.toStringAsFixed(2), l10n.currencySymbol)}',
        ),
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
              l10n.adminWithdrawalMarkPaid,
              style: TextStyle(color: Theme.of(ctx).colorScheme.onPrimary),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.adminMarkWithdrawalPaid(requestId: row.id);
      if (!mounted) return;
      context.showAppSnackBar(l10n.adminWithdrawalMarkedPaid);
      await _load();
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(payoutErrorText(l10n, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.pendingWithdrawals),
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
                    title: l10n.adminWithdrawalNone,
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
                                    l10n.adminWithdrawalManualNote,
                                    style: AppTextStyles.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final r = _rows[i - 1];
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
                                      '\u2068${r.driverName ?? r.driverId}\u2069 - \u2068${l10n.amountWithCurrency(r.amount.toStringAsFixed(2), l10n.currencySymbol)}\u2069',
                                      style: AppTextStyles.titleSmall,
                                    ),
                                  ),
                                  MoneyStatusChip(
                                    label: payoutStatusLabel(l10n, r.status),
                                    status: r.status,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                '${l10n.withdrawalMethod}: \u2068${_methodLabel(l10n, r.method)}\u2069 · ${r.createdAt.toIso8601String().substring(0, 10)}',
                                style: AppTextStyles.bodyMedium,
                              ),
                              if (r.rejectionReason != null &&
                                  r.rejectionReason!.isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  r.rejectionReason!,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: cs.error,
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              if (r.status == 'pending')
                                AdminActionButtons(
                                  buttons: [
                                    OutlinedButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _approve(r),
                                      child: adminActionLabel(l10n.approve),
                                    ),
                                    OutlinedButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _reject(r),
                                      child: adminActionLabel(l10n.reject),
                                    ),
                                  ],
                                )
                              else if (r.status == 'approved')
                                AdminActionButtons(
                                  buttons: [
                                    FilledButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _markPaid(r),
                                      child: adminActionLabel(
                                        l10n.adminWithdrawalMarkPaid,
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

  String _methodLabel(AppLocalizations l10n, String? method) {
    switch (method) {
      case 'bank_transfer':
      case 'Bank Transfer':
        return l10n.paymentBankTransfer;
      case 'instapay':
      case 'InstaPay':
        return l10n.paymentInstapay;
      case 'vodafone_cash':
      case 'Vodafone Cash':
        return l10n.paymentVodafoneCash;
      case 'cash':
      case 'Cash':
        return l10n.paymentCash;
      default:
        return method ?? '—';
    }
  }
}
