import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// Pending "work with us" requests (public.list_work_requests). Only the
/// owner can list and decide; the database enforces it, this page also hides
/// the buttons for everyone else.
final workRequestsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final res = await Supabase.instance.client.rpc(
        'list_work_requests',
        params: {'p_status': 'pending'},
      );
      if (res is List) {
        return res
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return const [];
    });

class AdminWorkRequestsPage extends ConsumerStatefulWidget {
  const AdminWorkRequestsPage({super.key});

  @override
  ConsumerState<AdminWorkRequestsPage> createState() =>
      _AdminWorkRequestsPageState();
}

class _AdminWorkRequestsPageState extends ConsumerState<AdminWorkRequestsPage> {
  String? _processingId;

  String _typeLabel(AppLocalizations l10n, String type) => switch (type) {
    'merchant' => l10n.workRequestTypeMerchant,
    'provider' => l10n.workRequestTypeProvider,
    'driver' => l10n.workRequestTypeDriver,
    _ => type,
  };

  Future<String?> _askReason(AppLocalizations l10n) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.adminWorkRequests),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(labelText: l10n.rejectionReason),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(l10n.reject),
          ),
        ],
      ),
    );
    controller.dispose();
    return (reason == null || reason.isEmpty) ? null : reason;
  }

  Future<void> _decide(
    Map<String, dynamic> req, {
    required bool approve,
  }) async {
    final l10n = AppLocalizations.of(context);
    final id = req['id']?.toString() ?? '';
    if (id.isEmpty) return;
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
    setState(() => _processingId = id);
    try {
      await Supabase.instance.client.rpc(
        'decide_work_request',
        params: {
          'p_id': id,
          'p_decision': approve ? 'approve' : 'reject',
          'p_reason': ?reason,
        },
      );
      ref.invalidate(workRequestsProvider);
      if (mounted) {
        context.showAppSnackBar(
          approve ? l10n.approvalSuccessful : l10n.rejectionSuccessful,
        );
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _processingId = null);
    }
  }

  Future<void> _showIdCard(String path) async {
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
                      padding: const EdgeInsets.all(32),
                      child: Text(l10n.workRequestIdCard),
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final async = ref.watch(workRequestsProvider);

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(l10n.adminWorkRequests),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(workRequestsProvider),
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => Center(
          child: PremiumEmptyState(
            art: GenieKind.error,
            icon: Icons.error_outline_rounded,
            title: l10n.error,
            message: appErrorText(context, e),
            actionLabel: l10n.retry,
            onAction: () => ref.invalidate(workRequestsProvider),
          ),
        ),
        data: (list) {
          if (list.isEmpty) {
            return PremiumEmptyState(
              art: GenieKind.verifyPending,
              icon: Icons.work_outline_rounded,
              title: l10n.adminWorkRequests,
              message: isOwner
                  ? l10n.workRequestsEmpty
                  : l10n.workRequestsOwnerOnly,
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(workRequestsProvider);
              await ref.read(workRequestsProvider.future);
            },
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: list.length,
              itemBuilder: (context, index) {
                final r = list[index];
                final id = r['id']?.toString() ?? '';
                final busy = _processingId == id;
                final idPath = r['id_card_path']?.toString();
                final optionalDocs = <String>[
                  if (r['has_driving_license'] == true)
                    l10n.workRequestDrivingLicense,
                  if (r['has_trade_license'] == true)
                    l10n.workRequestTradeLicense,
                  if (r['has_commercial_register'] == true)
                    l10n.workRequestCommercialRegister,
                ];
                return AnimatedFadeIn(
                  delay: Duration(milliseconds: 100 + index * 60),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: PremiumCard(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r['display_name']?.toString() ?? '',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_typeLabel(l10n, r['account_type']?.toString() ?? '')}'
                              ' · ${r['service'] ?? ''}',
                              style: TextStyle(color: cs.primary),
                            ),
                            const SizedBox(height: 8),
                            Text(r['full_name']?.toString() ?? ''),
                            if ((r['contact_phone']?.toString() ?? '')
                                .isNotEmpty)
                              Text(
                                r['contact_phone'].toString(),
                                textDirection: TextDirection.ltr,
                              ),
                            const SizedBox(height: 8),
                            if (idPath != null && idPath.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => _showIdCard(idPath),
                                icon: const Icon(Icons.badge_outlined),
                                label: Text(l10n.workRequestViewIdCard),
                              )
                            else
                              Text(l10n.workRequestNoIdCard),
                            if (optionalDocs.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  '${l10n.workRequestOptionalDocs}: ${optionalDocs.join('، ')}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            if (isOwner) ...[
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: busy
                                          ? null
                                          : () => _decide(r, approve: false),
                                      child: Text(l10n.reject),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: busy
                                          ? null
                                          : () => _decide(r, approve: true),
                                      child: busy
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : Text(l10n.approve),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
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
