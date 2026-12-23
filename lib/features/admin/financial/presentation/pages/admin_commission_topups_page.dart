import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/money_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/financial/domain/entities/admin_financial_entities.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

/// Owner review of merchant commission top-ups: the owner checks the actual
/// incoming transfer, credits the requested or a lower actually-received
/// amount, or rejects with a reason. A reply screenshot is uploaded before
/// the review call so the saved path always points at a real object.
class AdminCommissionTopupsPage extends ConsumerStatefulWidget {
  const AdminCommissionTopupsPage({super.key});

  @override
  ConsumerState<AdminCommissionTopupsPage> createState() =>
      _AdminCommissionTopupsPageState();
}

class _AdminCommissionTopupsPageState
    extends ConsumerState<AdminCommissionTopupsPage> {
  static const _statuses = ['pending', 'approved', 'rejected'];
  String? _busyId;

  // Owned by the state, not the dialog: the dialog route keeps building
  // while it animates out, so disposing them the moment showDialog returns
  // would touch a disposed controller. They are replaced on the next review
  // and disposed with the page.
  TextEditingController? _creditedController;
  TextEditingController? _reasonController;

  @override
  void dispose() {
    _creditedController?.dispose();
    _reasonController?.dispose();
    super.dispose();
  }

  String _label(String status, AppLocalizations l10n) => switch (status) {
    'approved' => l10n.statusApproved,
    'rejected' => l10n.statusRejected,
    _ => l10n.statusPending,
  };

  /// The signed URL is created on open only (60s TTL), never stored or
  /// pre-signed for the list, and re-signed on every retry. On mobile the
  /// bytes stay in memory; on web the browser's own HTTP cache may keep a
  /// 60s-signed image, which is accepted for this owner-only page.
  Future<void> _viewProof(String path) async {
    final l10n = AppLocalizations.of(context);
    Future<String> sign() => ref
        .read(adminFinancialRepositoryProvider)
        .commissionTopupProofUrl(path);
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          var future = sign();
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              void retry() => setDialogState(() => future = sign());
              return Dialog(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 480,
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
                  ),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.all(AppSpacing.d20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.commissionTopupProofTitle,
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Flexible(
                          child: FutureBuilder<String>(
                            future: future,
                            builder: (ctx, snap) {
                              if (snap.hasError) {
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(l10n.commissionTopupProofFailed),
                                    TextButton.icon(
                                      onPressed: retry,
                                      icon: const Icon(Icons.refresh),
                                      label: Text(l10n.retry),
                                    ),
                                  ],
                                );
                              }
                              final url = snap.data;
                              if (url == null) {
                                return const SizedBox(
                                  height: 120,
                                  child: Center(child: AppLoaderCircular()),
                                );
                              }
                              // Not inside a scroll view: the viewer owns
                              // pinch and pan, so a tall screenshot can be
                              // zoomed and dragged.
                              return InteractiveViewer(
                                child: Image.network(
                                  url,
                                  fit: BoxFit.contain,
                                  loadingBuilder: (_, child, progress) =>
                                      progress == null
                                      ? child
                                      : const SizedBox(
                                          height: 120,
                                          child: Center(
                                            child: AppLoaderCircular(),
                                          ),
                                        ),
                                  errorBuilder: (_, _, _) => TextButton.icon(
                                    onPressed: retry,
                                    icon: const Icon(Icons.refresh),
                                    label: Text(l10n.retry),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: Text(l10n.cancel),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  Future<void> _review(
    AdminCommissionTopup item, {
    required bool approve,
  }) async {
    final l10n = AppLocalizations.of(context);
    final symbol = l10n.currencySymbol;
    _creditedController?.dispose();
    _reasonController?.dispose();
    final creditedController = _creditedController = TextEditingController(
      text: approve ? item.amount.toStringAsFixed(2) : '',
    );
    final reasonController = _reasonController = TextEditingController();
    XFile? reply;
    Uint8List? replyBytes;
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> pickReply() async {
              final picked = await ImagePicker().pickImage(
                source: ImageSource.gallery,
                maxWidth: 1600,
                imageQuality: 85,
              );
              if (picked == null) return;
              final bytes = await picked.readAsBytes();
              setDialogState(() {
                reply = picked;
                replyBytes = bytes;
              });
            }

            return AlertDialog(
              scrollable: true,
              // Tight insets so a short screen with the keyboard open keeps
              // as much scroll area as possible.
              insetPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              actionsPadding: const EdgeInsetsDirectional.only(
                start: AppSpacing.md,
                end: AppSpacing.md,
                bottom: AppSpacing.sm,
              ),
              title: Text(
                approve
                    ? l10n.commissionTopupApproveTitle
                    : l10n.commissionTopupRejectTitle,
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.commissionTopupRequestedLine(
                      item.amount.toStringAsFixed(2),
                      symbol,
                    ),
                  ),
                  if (item.priorClaims.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        top: AppSpacing.sm,
                      ),
                      child: Text(
                        l10n.commissionTopupPriorClaims(
                          item.priorClaims.length,
                        ),
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.md),
                  if (approve)
                    TextField(
                      controller: creditedController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.commissionTopupCreditedAmount,
                      ),
                    ),
                  TextField(
                    controller: reasonController,
                    maxLength: 300,
                    buildCounter: (
                      _, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) => null,
                    decoration: InputDecoration(
                      labelText: l10n.commissionTopupReason,
                      helperText: l10n.commissionTopupReasonHint,
                      helperMaxLines: 4,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton.icon(
                    onPressed: pickReply,
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusLg,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(
                      reply == null
                          ? l10n.commissionTopupReplyAttach
                          : l10n.commissionTopupReplyChange,
                    ),
                  ),
                  if (replyBytes != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        top: AppSpacing.sm,
                      ),
                      child: SizedBox(
                        height: 120,
                        child: Image.memory(replyBytes!, fit: BoxFit.cover),
                      ),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(approve ? l10n.approve : l10n.reject),
                ),
              ],
            );
          },
        );
      },
    );
    final creditedText = creditedController.text.trim();
    final reason = reasonController.text.trim();
    if (submitted != true || !mounted) return;

    final credited = double.tryParse(creditedText);
    if (approve && (credited == null || credited <= 0)) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.enterValidAmount)));
      return;
    }
    if (approve && !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(creditedText)) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.commissionTopupCreditScale)),
      );
      return;
    }
    if (approve && credited! > item.amount) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.commissionTopupCreditTooHigh)),
      );
      return;
    }
    if ((approve && credited! < item.amount || !approve) && reason.length < 3) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.commissionTopupReasonRequired)),
      );
      return;
    }

    // Explicit confirm of shop + requested + credited amount before the
    // review posts: this is the money action.
    if (!mounted) return;
    final creditAmount = credited ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(l10n.commissionTopupConfirmTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.commissionTopupConfirmShop(
                item.merchantName ?? item.merchantId,
              ),
            ),
            if ((item.reference ?? '').isNotEmpty)
              Text(
                l10n.commissionTopupConfirmRef(item.reference!),
                style: AppTextStyles.bodySmall,
              ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.commissionTopupConfirmRequested(
                item.amount.toStringAsFixed(2),
                symbol,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            if (approve)
              Text(
                creditAmount < item.amount
                    ? l10n.commissionTopupConfirmCreditLower(
                        creditAmount.toStringAsFixed(2),
                        symbol,
                      )
                    : l10n.commissionTopupConfirmCredit(
                        creditAmount.toStringAsFixed(2),
                        symbol,
                      ),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: creditAmount < item.amount
                      ? Theme.of(ctx).colorScheme.error
                      : null,
                ),
              )
            else
              Text(
                l10n.commissionTopupConfirmRejectNote,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(ctx).colorScheme.error,
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyId = item.id);
    try {
      final repo = ref.read(adminFinancialRepositoryProvider);
      // Upload the reply screenshot BEFORE the review call so the referenced
      // object always exists when the path is saved (INVALID_PROOF retry).
      String? replyPath;
      if (replyBytes != null) {
        replyPath = await repo.uploadCommissionTopupReply(
          topupId: item.id,
          bytes: replyBytes!,
          contentType: reply?.mimeType ?? 'image/jpeg',
        );
      }
      final result = await repo.reviewCommissionTopup(
        item.id,
        approve: approve,
        reason: reason.isEmpty ? null : reason,
        approvedAmount: approve ? credited : null,
        reviewProofPath: replyPath,
      );
      if (!mounted) return;
      final ok = result['ok'] == true;
      if (ok) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.commissionTopupSaved)),
        );
        ref.invalidate(adminCommissionTopupsProvider);
      } else {
        final code = (result['code'] ?? 'ERROR').toString();
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(_reviewErrorText(l10n, code))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  /// Known server codes get plain copy; anything else falls back to the
  /// code so a new server error is never silently swallowed.
  String _reviewErrorText(AppLocalizations l10n, String code) => switch (code) {
    'INVALID_AMOUNT' => l10n.commissionTopupErrInvalidAmount,
    'REASON_REQUIRED' => l10n.commissionTopupErrReasonRequired,
    'INVALID_PROOF' => l10n.commissionTopupErrInvalidProof,
    'FORBIDDEN' => l10n.commissionTopupErrForbidden,
    _ => l10n.commissionTopupFailed(code),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final topups = ref.watch(adminCommissionTopupsProvider);
    final filter = ref.watch(adminCommissionTopupStatusFilterProvider);
    final symbol = l10n.currencySymbol;
    return Scaffold(
      // The page has no text field; dialogs handle the keyboard themselves.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: Text(l10n.commissionTopupsTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.all(AppSpacing.md),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final s in _statuses)
                  ChoiceChip(
                    label: Text(_label(s, l10n)),
                    selected: filter == s,
                    onSelected: (_) =>
                        ref
                                .read(
                                  adminCommissionTopupStatusFilterProvider
                                      .notifier,
                                )
                                .state =
                            s,
                  ),
              ],
            ),
          ),
          Expanded(
            child: topups.when(
              loading: () => const Center(child: AppLoaderCircular()),
              error: (e, _) => PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline_rounded,
                title: l10n.error,
                message: appErrorText(context, e),
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(adminCommissionTopupsProvider),
              ),
              data: (items) => items.isEmpty
                  ? PremiumEmptyState(
                      art: GenieKind.emptyWallet,
                      icon: Icons.price_check_rounded,
                      title: l10n.commissionTopupsTitle,
                      message: l10n.commissionTopupsEmpty,
                    )
                  : RefreshIndicator(
                      onRefresh: () async =>
                          ref.invalidate(adminCommissionTopupsProvider),
                      child: ListView.builder(
                        padding: const EdgeInsetsDirectional.all(AppSpacing.md),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final item = items[i];
                          final busy = _busyId == item.id;
                          return Padding(
                            padding: const EdgeInsetsDirectional.only(
                              bottom: AppSpacing.md,
                            ),
                            child: PremiumCard(
                              padding: const EdgeInsetsDirectional.all(
                                AppSpacing.md,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item.merchantName ?? item.merchantId,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                      ),
                                      Flexible(
                                        child: _StatusBadge(
                                          label: _label(item.status, l10n),
                                          status: item.status,
                                        ),
                                      ),
                                    ],
                                  ),
                                  MoneyText(
                                    l10n.amountWithCurrency(
                                      item.amount.toStringAsFixed(2),
                                      symbol,
                                    ),
                                  ),
                                  if ((item.reference ?? '').isNotEmpty)
                                    Text(
                                      item.reference!,
                                      style: AppTextStyles.bodySmall,
                                    ),
                                  if (item.priorClaims.isNotEmpty)
                                    Text(
                                      l10n.commissionTopupPriorClaims(
                                        item.priorClaims.length,
                                      ),
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                    ),
                                  if (item.status == 'approved' &&
                                      item.approvedAmount != null)
                                    Text(
                                      l10n.commissionTopupCreditedOf(
                                        item.approvedAmount!.toStringAsFixed(2),
                                        item.amount.toStringAsFixed(2),
                                        symbol,
                                      ),
                                    ),
                                  if ((item.reviewReason ?? '').isNotEmpty)
                                    Text(
                                      l10n.commissionTopupReasonLine(
                                        item.reviewReason!,
                                      ),
                                      style: AppTextStyles.bodySmall,
                                    ),
                                  OverflowBar(
                                    spacing: AppSpacing.sm,
                                    children: [
                                      if ((item.proofPath ?? '').isNotEmpty)
                                        TextButton.icon(
                                          onPressed: () =>
                                              _viewProof(item.proofPath!),
                                          icon: const Icon(Icons.receipt_long),
                                          label: Text(
                                            l10n.commissionTopupProofView,
                                          ),
                                        ),
                                      if ((item.reviewProofPath ?? '')
                                          .isNotEmpty)
                                        TextButton.icon(
                                          onPressed: () =>
                                              _viewProof(item.reviewProofPath!),
                                          icon: const Icon(Icons.reply),
                                          label: Text(
                                            l10n.commissionTopupReplyView,
                                          ),
                                        ),
                                      if (item.status == 'pending') ...[
                                        FilledButton(
                                          onPressed: busy
                                              ? null
                                              : () => _review(
                                                  item,
                                                  approve: true,
                                                ),
                                          child: Text(l10n.approve),
                                        ),
                                        OutlinedButton(
                                          onPressed: busy
                                              ? null
                                              : () => _review(
                                                  item,
                                                  approve: false,
                                                ),
                                          child: Text(l10n.reject),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Non-interactive status label: a tinted badge, visually distinct from the
/// tappable filter chips above the list.
class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.status});

  final String label;
  final String status;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = switch (status) {
      'approved' => dark ? AppColors.successDark : AppColors.successLight,
      'rejected' => Theme.of(context).colorScheme.error,
      // Darker than AppColors.warningLight: F57C00 on its own 14% tint is
      // under 4.5:1; 8A5A00 passes on light surfaces.
      _ => dark ? AppColors.warningDark : AppColors.warningTextLight,
    };
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 10,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppSpacing.d20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: AppTextStyles.bodySmall.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
