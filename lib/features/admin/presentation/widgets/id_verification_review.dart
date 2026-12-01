import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/id_verification_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';

/// The owner review of a customer ID verification (578 client half), inside
/// the work-with-us review area. decide_id_verification is owner-only
/// server-side; the whole page is owner-only client-side too.

Color idVerificationStatusColor(ColorScheme cs, String status) =>
    switch (status) {
      'verified' => Colors.green,
      'rejected' => cs.error,
      'cancelled' => cs.outline,
      _ => cs.tertiary,
    };

String idVerificationStatusLabel(AppLocalizations l10n, String status) =>
    switch (status) {
      'verified' => l10n.idVerificationVerified,
      'rejected' => l10n.idVerificationRejected,
      'cancelled' => l10n.cancelled,
      _ => l10n.idVerificationPending,
    };

String _formatSubmitted(String? iso) {
  final dt = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '';
  return DateFormat('yyyy-MM-dd HH:mm').format(dt);
}

class IdVerificationCard extends StatelessWidget {
  const IdVerificationCard({super.key, required this.row, this.onViewDetails});

  final Map<String, dynamic> row;
  final VoidCallback? onViewDetails;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final status = row['status']?.toString() ?? 'pending';
    final color = idVerificationStatusColor(cs, status);
    return PremiumCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onViewDetails,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.person_outline_rounded,
                  color: cs.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['full_name']?.toString() ?? '',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if ((row['phone']?.toString() ?? '').isNotEmpty)
                      Text(
                        row['phone'].toString(),
                        textDirection: ui.TextDirection.ltr,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    Text(
                      _formatSubmitted(row['created_at']?.toString()),
                      textDirection: ui.TextDirection.ltr,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // The pill lives under the text, not beside it: at 320 dp
                    // with text scale 2 a side pill squeezes the name to one
                    // letter per line (#312).
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          idVerificationStatusLabel(l10n, status),
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: color,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: cs.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class IdVerificationDetailSheet extends ConsumerStatefulWidget {
  const IdVerificationDetailSheet({
    super.key,
    required this.verificationId,
    required this.scrollController,
    this.onDecided,
  });

  final String verificationId;
  final ScrollController scrollController;
  final VoidCallback? onDecided;

  @override
  ConsumerState<IdVerificationDetailSheet> createState() =>
      _IdVerificationDetailSheetState();
}

class _IdVerificationDetailSheetState
    extends ConsumerState<IdVerificationDetailSheet> {
  bool _busy = false;

  static final _imageExt = RegExp(
    r'\.(jpe?g|png|webp|gif|heic)$',
    caseSensitive: false,
  );

  Future<String?> _askReason(AppLocalizations l10n) async {
    final name =
        ref
            .read(idVerificationDetailProvider(widget.verificationId))
            .asData
            ?.value?['full_name']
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
                Text(l10n.idVerificationRejectReasonHint),
                if (name.isNotEmpty)
                  Text(
                    name,
                    style: Theme.of(dialogContext).textTheme.bodyMedium,
                  ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: l10n.idVerificationRejectReasonHint,
                    errorText: showHint ? l10n.idVerificationRejectReasonHint : null,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.idVerificationReasonShownToCustomer,
                  style: Theme.of(dialogContext).textTheme.bodySmall,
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
    return reason;
  }

  Future<void> _decide({required bool approve}) async {
    final l10n = AppLocalizations.of(context);
    String? reason;
    if (approve) {
      final confirmed = await ConfirmDialog.show(
        context,
        title: l10n.workRequestsTabIdVerifications,
        message: l10n.confirmApproveVerification,
        confirmLabel: l10n.approve,
      );
      if (!confirmed || !mounted) return;
    } else {
      reason = await _askReason(l10n);
      if (reason == null || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await decideIdVerification(widget.verificationId, approve, reason);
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
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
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
    final async = ref.watch(idVerificationDetailProvider(widget.verificationId));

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
              child: Text(l10n.idVerificationsEmpty),
            ),
          );
        }
        final status = r['status']?.toString() ?? 'pending';
        final path = r['id_card_path']?.toString() ?? '';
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
              l10n.workRequestsTabIdVerifications,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              idVerificationStatusLabel(l10n, status),
              style: TextStyle(
                color: idVerificationStatusColor(cs, status),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            _field(l10n.workRequestFieldFullName, r['full_name']?.toString()),
            _field(l10n.phone, r['phone']?.toString(), ltr: true),
            _field(
              l10n.workRequestSubmittedAt,
              _formatSubmitted(r['created_at']?.toString()),
              ltr: true,
            ),
            if (status == 'rejected')
              _field(l10n.rejectionReason, r['rejection_reason']?.toString()),
            const SizedBox(height: AppSpacing.sm),
            if (path.isNotEmpty)
              Row(
                children: [
                  Icon(
                    _imageExt.hasMatch(path)
                        ? Icons.image_outlined
                        : Icons.picture_as_pdf_outlined,
                    color: cs.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(l10n.workRequestIdCard)),
                  if (_imageExt.hasMatch(path))
                    IconButton(
                      tooltip: l10n.viewDocument,
                      icon: const Icon(Icons.visibility_outlined),
                      onPressed: () => _viewDocument(path, l10n.workRequestIdCard),
                    ),
                  IconButton(
                    tooltip: l10n.downloadImage,
                    icon: const Icon(Icons.download_rounded),
                    onPressed: () =>
                        _downloadDocument(path, l10n.workRequestIdCard),
                  ),
                ],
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
