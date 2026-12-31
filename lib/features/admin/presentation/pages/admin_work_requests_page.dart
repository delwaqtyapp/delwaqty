import 'dart:io';

import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:ui' as ui;

import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/id_verification_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/id_verification_review.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_options.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// The merged Applications page (PR2): every work request with every
/// submitted field and every uploaded document, one tap away.
///
/// The 555 gate is owner-only until the owner explicitly grants
/// MEMBER_MODERATE, so this page is owner-only client-side too: non-owners
/// get the workRequestsOwnerOnly empty state and none of the entry points
/// (quick-actions urgent boxes, Members tile, Settings tile) render for
/// them. decide_work_request stays owner-only server-side.
class AdminWorkRequestsPage extends ConsumerStatefulWidget {
  const AdminWorkRequestsPage({
    super.key,
    this.focusId,
    this.focusType,
    this.focusTab,
  });

  /// Set by the router from ?id= (push-notification deep link): the detail
  /// sheet for that application opens as soon as the page builds, whatever
  /// status filter is active.
  final String? focusId;

  /// Set by the router from ?type= (urgent-box deep link): preselects the
  /// type filter.
  final String? focusType;

  /// Set by the router from ?tab= (578 verification-notification deep link):
  /// 'id-verifications' opens the customer ID-verification inbox instead of
  /// the work-request applications.
  final String? focusTab;

  @override
  ConsumerState<AdminWorkRequestsPage> createState() =>
      _AdminWorkRequestsPageState();
}

class _AdminWorkRequestsPageState extends ConsumerState<AdminWorkRequestsPage> {
  static const _types = ['merchant', 'provider', 'driver'];

  String _status = 'pending';
  String _type = 'all';
  String _tab = 'applications';
  bool _focusHandled = false;

  @override
  void initState() {
    super.initState();
    final t = widget.focusType;
    if (t != null && _types.contains(t)) _type = t;
    if (widget.focusTab == 'id-verifications') _tab = 'id-verifications';
    final focus = widget.focusId;
    if (focus != null && focus.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _focusHandled) return;
        _focusHandled = true;
        if (_tab == 'id-verifications') {
          _openIdDetail(focus);
        } else {
          _openDetail(focus);
        }
      });
    }
  }

  Future<void> _openIdDetail(String id) async {
    final decided = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, scrollController) => IdVerificationDetailSheet(
          verificationId: id,
          scrollController: scrollController,
          onDecided: () {
            ref.invalidate(idVerificationsProvider);
            ref.invalidate(idVerificationDetailProvider(id));
          },
        ),
      ),
    );
    if (decided != null && mounted) {
      final l10n = AppLocalizations.of(context);
      context.showAppSnackBar(
        decided ? l10n.approvalSuccessful : l10n.rejectionSuccessful,
      );
    }
  }

  Future<void> _openDetail(String id) async {
    final decided = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, scrollController) => WorkRequestDetailSheet(
          requestId: id,
          scrollController: scrollController,
          onDecided: () {
            ref.invalidate(workRequestsProvider);
            ref.invalidate(workRequestDetailProvider(id));
            ref.invalidate(pendingWorkRequestCountsProvider);
          },
        ),
      ),
    );
    // The snackbar lives on the page context so it survives the sheet.
    if (decided != null && mounted) {
      final l10n = AppLocalizations.of(context);
      context.showAppSnackBar(
        decided ? l10n.approvalSuccessful : l10n.rejectionSuccessful,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    // Each RPC is watched only on the tab that needs it: the tabs use
    // different status vocabularies and neither call should fire for the
    // other tab.
    final async = _tab == 'applications'
        ? ref.watch(workRequestsProvider(_status))
        : null;
    final idAsync = _tab == 'id-verifications'
        ? ref.watch(idVerificationsProvider(_status))
        : null;

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(
          l10n.workRequestsTitleShort,
          textScaler: TextScaler.linear(
            MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4),
          ),
        ),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(workRequestsProvider(_status)),
          ),
        ],
      ),
      body: !isOwner
          ? PremiumEmptyState(
              art: GenieKind.verifyPending,
              icon: Icons.work_outline_rounded,
              title: l10n.adminWorkRequests,
              message: l10n.workRequestsOwnerOnly,
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (final (value, label) in [
                        ('applications', l10n.workRequestsTabApplications),
                        (
                          'id-verifications',
                          l10n.workRequestsTabIdVerifications,
                        ),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: _tab == value,
                          onSelected: (_) => setState(() {
                            _tab = value;
                            // The tabs use different status vocabularies
                            // (approved/cancelled vs verified): a foreign
                            // status must never reach the other tab's RPC.
                            _status = 'pending';
                          }),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.status,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final (value, label)
                              in _tab == 'id-verifications'
                                  ? [
                                      ('pending', l10n.idVerificationPending),
                                      ('verified', l10n.idVerificationVerified),
                                      ('rejected', l10n.idVerificationRejected),
                                      ('all', l10n.all),
                                    ]
                                  : [
                                      ('pending', l10n.pending),
                                      ('approved', l10n.approved),
                                      ('rejected', l10n.rejected),
                                      ('cancelled', l10n.cancelled),
                                      ('all', l10n.all),
                                    ])
                            ChoiceChip(
                              label: Text(label),
                              selected: _status == value,
                              onSelected: (_) =>
                                  setState(() => _status = value),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_tab == 'applications')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.workRequestFilterType,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (final (value, label) in [
                              ('all', l10n.all),
                              ('merchant', l10n.workRequestTypeMerchant),
                              ('provider', l10n.workRequestTypeProvider),
                              ('driver', l10n.workRequestTypeDriver),
                            ])
                              ChoiceChip(
                                label: Text(label),
                                selected: _type == value,
                                onSelected: (_) =>
                                    setState(() => _type = value),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                if (_tab == 'id-verifications')
                  Expanded(
                    child: idAsync!.when(
                      loading: () => const Center(child: AppLoaderCircular()),
                      error: (e, _) => Center(
                        child: PremiumEmptyState(
                          art: GenieKind.error,
                          icon: Icons.error_outline_rounded,
                          title: l10n.error,
                          message: appErrorText(context, e),
                          actionLabel: l10n.retry,
                          onAction: () =>
                              ref.invalidate(idVerificationsProvider(_status)),
                        ),
                      ),
                      data: (list) {
                        if (list.isEmpty) {
                          return PremiumEmptyState(
                            art: GenieKind.verifyPending,
                            icon: Icons.badge_outlined,
                            title: l10n.workRequestsTabIdVerifications,
                            message: l10n.idVerificationsEmpty,
                          );
                        }
                        return RefreshIndicator(
                          onRefresh: () async {
                            ref.invalidate(idVerificationsProvider(_status));
                            await ref.read(
                              idVerificationsProvider(_status).future,
                            );
                          },
                          child: ListView.builder(
                            padding: const EdgeInsets.all(AppSpacing.lg),
                            itemCount: list.length,
                            itemBuilder: (context, index) {
                              final r = list[index];
                              final id = r['id']?.toString() ?? '';
                              return AnimatedFadeIn(
                                delay: Duration(milliseconds: 100 + index * 60),
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.md,
                                  ),
                                  child: IdVerificationCard(
                                    row: r,
                                    onViewDetails: id.isEmpty
                                        ? null
                                        : () => _openIdDetail(id),
                                  ),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
                  )
                else
                  Expanded(
                    child: async!.when(
                      loading: () => const Center(child: AppLoaderCircular()),
                      error: (e, _) => Center(
                        child: PremiumEmptyState(
                          art: GenieKind.error,
                          icon: Icons.error_outline_rounded,
                          title: l10n.error,
                          message: appErrorText(context, e),
                          actionLabel: l10n.retry,
                          onAction: () =>
                              ref.invalidate(workRequestsProvider(_status)),
                        ),
                      ),
                      data: (rows) {
                        final list = _type == 'all'
                            ? rows
                            : rows
                                  .where(
                                    (r) =>
                                        r['account_type']?.toString() == _type,
                                  )
                                  .toList();
                        if (list.isEmpty) {
                          return PremiumEmptyState(
                            art: GenieKind.verifyPending,
                            icon: Icons.work_outline_rounded,
                            title: l10n.adminWorkRequests,
                            message: switch (_status) {
                              'approved' => l10n.workRequestsEmptyApproved,
                              'rejected' => l10n.workRequestsEmptyRejected,
                              'all' => l10n.workRequestsEmptyAll,
                              _ => l10n.workRequestsEmpty,
                            },
                          );
                        }
                        return RefreshIndicator(
                          onRefresh: () async {
                            ref.invalidate(workRequestsProvider(_status));
                            await ref.read(
                              workRequestsProvider(_status).future,
                            );
                          },
                          child: ListView.builder(
                            padding: const EdgeInsets.all(AppSpacing.lg),
                            itemCount: list.length,
                            itemBuilder: (context, index) {
                              final r = list[index];
                              final id = r['id']?.toString() ?? '';
                              return AnimatedFadeIn(
                                delay: Duration(milliseconds: 100 + index * 60),
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.md,
                                  ),
                                  child: _WorkRequestCard(
                                    request: r,
                                    onViewDetails: id.isEmpty
                                        ? null
                                        : () => _openDetail(id),
                                  ),
                                ),
                              );
                            },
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

String workRequestTypeLabel(AppLocalizations l10n, String type) =>
    switch (type) {
      'merchant' => l10n.workRequestTypeMerchant,
      'provider' => l10n.workRequestTypeProvider,
      'driver' => l10n.workRequestTypeDriver,
      'area_admin' => l10n.workRequestTypeAreaAdmin,
      _ => type,
    };

String workRequestStatusLabel(AppLocalizations l10n, String status) =>
    switch (status) {
      'approved' => l10n.approved,
      'rejected' => l10n.rejected,
      'cancelled' => l10n.cancelled,
      _ => l10n.pending,
    };

Color workRequestStatusColor(ColorScheme cs, String status) => switch (status) {
  'approved' => cs.primaryForeground,
  'rejected' => cs.error,
  'cancelled' => cs.outline,
  _ => cs.tertiary,
};

String _formatSubmitted(String? iso) {
  final dt = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '';
  return DateFormat('yyyy-MM-dd HH:mm').format(dt);
}

/// Subtitle: localized type label plus the service label map (never the raw
/// code) when a service was submitted.
String workRequestSubtitle(AppLocalizations l10n, Map<String, dynamic> r) {
  final type = workRequestTypeLabel(l10n, r['account_type']?.toString() ?? '');
  final service = r['service']?.toString() ?? '';
  // 'area_admin' is the service the database writes for the role, not a service
  // the applicant chose: the row's meaning is its region.
  if (service.isEmpty || service == 'area_admin') return type;
  return '$type · ${workServiceLabel(l10n, service)}';
}

class _WorkRequestCard extends StatelessWidget {
  const _WorkRequestCard({required this.request, this.onViewDetails});

  final Map<String, dynamic> request;
  final VoidCallback? onViewDetails;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final r = request;
    final status = r['status']?.toString() ?? 'pending';
    // The cancelled pill inks its label with the colour it also tints at 12%,
    // and cs.outline on that tint measures 3.69:1 in light and 3.85:1 in dark -
    // both under the 4.5 line for text. The tint stays as it is; the ink moves
    // to a token that is strong enough on it. textMutedStrong is the token that
    // exists for text on a light tinted chip (6.25:1 there), and its own note
    // says dark mode follows onSurfaceVariant instead (7.15:1 there), which is
    // what this does rather than inking dark text with a light-mode token.
    final statusTextColor = status != 'cancelled'
        ? workRequestStatusColor(cs, status)
        : cs.brightness == Brightness.light
        ? AppColors.textMutedStrong
        : cs.onSurfaceVariant;
    return PremiumCard(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    r['display_name']?.toString() ?? '',
                    // Capped scale: uncapped, a long single-word name
                    // breaks mid-word at scale 2 (#312 review).
                    textScaler: TextScaler.linear(
                      MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5),
                    ),
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: workRequestStatusColor(
                      cs,
                      status,
                    ).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
                  ),
                  child: Text(
                    workRequestStatusLabel(l10n, status),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: statusTextColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              workRequestSubtitle(l10n, r),
              style: TextStyle(color: cs.primaryForeground),
            ),
            if (_formatSubmitted(r['created_at']?.toString()).isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${l10n.workRequestSubmittedAt}:',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              // Own LTR paragraph: mixed into the RTL label line, the
              // numeric date gets bidi-reordered (#312 review).
              Text(
                _formatSubmitted(r['created_at']?.toString()),
                textDirection: ui.TextDirection.ltr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: onViewDetails,
                icon: const Icon(Icons.visibility_outlined),
                label: Text(l10n.workRequestViewDetails),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full application: every submitted field and every uploaded document with
/// view (images) + download, plus the owner-only approve/reject actions
/// while the request is still pending. Pops with true/false after a
/// decision so the page can toast on its own context.
class WorkRequestDetailSheet extends ConsumerStatefulWidget {
  const WorkRequestDetailSheet({
    super.key,
    required this.requestId,
    required this.scrollController,
    this.onDecided,
  });

  final String requestId;
  final ScrollController scrollController;
  final VoidCallback? onDecided;

  @override
  ConsumerState<WorkRequestDetailSheet> createState() =>
      _WorkRequestDetailSheetState();
}

class _WorkRequestDetailSheetState
    extends ConsumerState<WorkRequestDetailSheet> {
  bool _busy = false;

  static final _imageExt = RegExp(
    r'\.(jpe?g|png|webp|gif|heic)$',
    caseSensitive: false,
  );

  Future<String?> _askReason(AppLocalizations l10n) async {
    final applicant =
        ref
            .read(workRequestDetailProvider(widget.requestId))
            .asData
            ?.value?['display_name']
            ?.toString() ??
        '';
    final controller = TextEditingController();
    var showHint = false;
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return AlertDialog(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.workRequestRejectTitle),
                if (applicant.isNotEmpty)
                  Text(
                    applicant,
                    style: Theme.of(dialogContext).textTheme.bodyMedium,
                  ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: l10n.rejectionReason),
                  onChanged: (_) {
                    if (showHint) setDialogState(() => showHint = false);
                  },
                ),
                if (showHint)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        l10n.workRequestReasonRequired,
                        style: TextStyle(
                          color: Theme.of(dialogContext).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () {
                  final text = controller.text.trim();
                  if (text.isEmpty) {
                    setDialogState(() => showHint = true);
                    return;
                  }
                  Navigator.of(dialogContext).pop(text);
                },
                child: Text(l10n.reject),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    return (reason == null || reason.isEmpty) ? null : reason;
  }

  Future<void> _decide({required bool approve}) async {
    final l10n = AppLocalizations.of(context);
    String? reason;
    if (approve) {
      final confirmed = await ConfirmDialog.show(
        context,
        title: l10n.adminWorkRequests,
        message: l10n.workRequestConfirmApprove,
        confirmLabel: l10n.approve,
      );
      if (!confirmed || !mounted) return;
    } else {
      reason = await _askReason(l10n);
      if (reason == null || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        'decide_work_request',
        params: {
          'p_id': widget.requestId,
          'p_decision': approve ? 'approve' : 'reject',
          'p_reason': ?reason,
        },
      );
      widget.onDecided?.call();
      if (mounted) Navigator.of(context).pop(approve);
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _viewDocument(String path, String label) async {
    final l10n = AppLocalizations.of(context);
    try {
      final url = await Supabase.instance.client.storage
          .from('identity-documents')
          .createSignedUrl(path, 300);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: AlignmentDirectional.topEnd,
                child: IconButton(
                  tooltip: l10n.close,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ),
              Flexible(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stack) => Padding(
                      padding: const EdgeInsets.all(AppSpacing.xxl),
                      child: Text(label),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    }
  }

  Future<void> _downloadDocument(String path, String label) async {
    File? file;
    try {
      final bytes = await Supabase.instance.client.storage
          .from('identity-documents')
          .download(path);
      final dir = await getTemporaryDirectory();
      file = File('${dir.path}/${path.split('/').last}');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(file.path)], subject: label);
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    } finally {
      // The share sheet has returned; the temp copy is no longer needed.
      try {
        if (file != null && await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  Widget _field(String label, String? value, {bool ltr = false}) {
    if (value == null || value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(
            value,
            textDirection: ltr ? ui.TextDirection.ltr : null,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final async = ref.watch(workRequestDetailProvider(widget.requestId));

    return async.when(
      loading: () => const Center(child: AppLoaderCircular()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(appErrorText(context, e)),
        ),
      ),
      data: (r) {
        if (r == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(l10n.workRequestsEmpty),
            ),
          );
        }
        final status = r['status']?.toString() ?? 'pending';
        final phone = (r['contact_phone']?.toString() ?? '').isNotEmpty
            ? r['contact_phone'].toString()
            : r['phone']?.toString();
        final docs = <(String, String)>[
          if ((r['id_card_path']?.toString() ?? '').isNotEmpty)
            (l10n.workRequestIdCard, r['id_card_path'].toString()),
          if ((r['driving_license_path']?.toString() ?? '').isNotEmpty)
            (
              l10n.workRequestDrivingLicense,
              r['driving_license_path'].toString(),
            ),
          if ((r['trade_license_path']?.toString() ?? '').isNotEmpty)
            (l10n.workRequestTradeLicense, r['trade_license_path'].toString()),
          if ((r['commercial_register_path']?.toString() ?? '').isNotEmpty)
            (
              l10n.workRequestCommercialRegister,
              r['commercial_register_path'].toString(),
            ),
        ];
        return ListView(
          controller: widget.scrollController,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.xxl,
          ),
          children: [
            Text(
              l10n.workRequestDetails,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${workRequestTypeLabel(l10n, r['account_type']?.toString() ?? '')}'
              ' · ${workRequestStatusLabel(l10n, status)}',
              style: TextStyle(
                color: workRequestStatusColor(cs, status),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            _field(l10n.workRequestFieldFullName, r['full_name']?.toString()),
            _field(l10n.email, r['email']?.toString(), ltr: true),
            _field(l10n.phone, phone, ltr: true),
            if (r['account_type']?.toString() != 'area_admin')
              _field(
                l10n.workRequestFieldService,
                (r['service']?.toString() ?? '').isEmpty
                    ? null
                    : workServiceLabel(l10n, r['service'].toString()),
              ),
            // The applicant's own words: the owner asked that they state why
            // they want to work with us, and the office reads it here before
            // calling them.
            if ((r['why_text']?.toString() ?? '').isNotEmpty)
              _field(l10n.workRequestFieldWhy, r['why_text']?.toString()),
            _field(
              l10n.workRequestSubmittedAt,
              _formatSubmitted(r['created_at']?.toString()),
              ltr: true,
            ),
            if (status == 'rejected')
              _field(l10n.rejectionReason, r['rejection_reason']?.toString()),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.workRequestDocuments,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (docs.isEmpty)
              Text(
                l10n.workRequestNoDocuments,
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              for (final (label, path) in docs)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    children: [
                      Icon(
                        _imageExt.hasMatch(path)
                            ? Icons.image_outlined
                            : Icons.picture_as_pdf_outlined,
                        color: cs.primaryForeground,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: Text(label)),
                      // Only images can be previewed inline; other files
                      // (PDFs) are download-only.
                      if (_imageExt.hasMatch(path))
                        IconButton(
                          tooltip: l10n.viewDocument,
                          icon: const Icon(Icons.visibility_outlined),
                          onPressed: () => _viewDocument(path, label),
                        ),
                      IconButton(
                        tooltip: l10n.downloadImage,
                        icon: const Icon(Icons.download_rounded),
                        onPressed: () => _downloadDocument(path, label),
                      ),
                    ],
                  ),
                ),
            if (isOwner && status == 'pending') ...[
              const SizedBox(height: AppSpacing.lg),
              LayoutBuilder(
                builder: (context, constraints) {
                  final reject = OutlinedButton(
                    onPressed: _busy ? null : () => _decide(approve: false),
                    child: Text(l10n.reject),
                  );
                  final approve = FilledButton(
                    onPressed: _busy ? null : () => _decide(approve: true),
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.approve),
                  );
                  // Narrow sheets (small widths, large text scale): stack
                  // full-width buttons so labels never wrap mid-word.
                  if (constraints.maxWidth < 340) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        reject,
                        const SizedBox(height: AppSpacing.sm),
                        approve,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: reject),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: approve),
                    ],
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }
}
