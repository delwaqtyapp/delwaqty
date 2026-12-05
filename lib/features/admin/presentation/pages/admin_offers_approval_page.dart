import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// Offer approval request types handled by this queue.
const _offerApprovalTypes = {'offer_approve', 'offer_publish'};

/// True when [request] is a pending offer approval/publish request.
///
/// Pure helper (unit-tested). The queue shows ONLY offer requests; campaign
/// and admin requests stay in the generic approvals center.
bool isOfferApprovalRequest(Map<String, dynamic> request) {
  final type = request['request_type'] as String?;
  if (type == null || !_offerApprovalTypes.contains(type)) return false;
  return request['state'] == 'pending';
}

/// Display title of an offer request: payload title, else the offer code,
/// else a short entity id. Never invents a title.
String offerRequestTitle(Map<String, dynamic> request) {
  final payload = request['payload'];
  if (payload is Map) {
    for (final key in ['title', 'name_ar', 'code']) {
      final value = payload[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
  }
  final entityId = request['entity_id'] as String?;
  if (entityId != null && entityId.isNotEmpty) {
    return entityId.length > 8 ? entityId.substring(0, 8) : entityId;
  }
  return '';
}

/// Merchant display name from the request payload, if the filing side
/// provided one (the offers-approval migration files it). Null otherwise.
String? offerRequestMerchantName(Map<String, dynamic> request) {
  final payload = request['payload'];
  if (payload is Map) {
    for (final key in ['merchant_name', 'merchantName']) {
      final value = payload[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
  }
  return null;
}

/// Region id of an offer request from its payload (`region_id`, else the
/// first entry of `targets`). Null when the filing side filed no region
/// (national offer).
String? offerRequestRegionId(Map<String, dynamic> request) {
  final payload = request['payload'];
  if (payload is Map) {
    final regionId = payload['region_id'];
    if (regionId is String && regionId.isNotEmpty) return regionId;
    final targets = payload['targets'];
    if (targets is List && targets.isNotEmpty) {
      final first = targets.first;
      if (first is String && first.isNotEmpty) return first;
    }
  }
  return null;
}

/// Region display name from the request payload, if the filing side provided
/// one. Null otherwise (the card then resolves the id via [regionByIdProvider]).
String? offerRequestRegionName(Map<String, dynamic> request, String lang) {
  final payload = request['payload'];
  if (payload is Map) {
    final ar = payload['region_name_ar'];
    final en = payload['region_name_en'];
    final plain = payload['region_name'];
    if (lang == 'en') {
      if (en is String && en.trim().isNotEmpty) return en;
      if (ar is String && ar.trim().isNotEmpty) return ar;
    } else {
      if (ar is String && ar.trim().isNotEmpty) return ar;
      if (en is String && en.trim().isNotEmpty) return en;
    }
    if (plain is String && plain.trim().isNotEmpty) return plain;
  }
  return null;
}

/// Offers approval queue (SPEC §3.3, mockup screen 2).
///
/// EVERY offer needs admin approval before publishing. A merchant creates an
/// offer → it waits here as "بانتظار موافقة الإدمن" (visible to the merchant,
/// NOT published, NOT shown to customers) → the admin for that region
/// approves or rejects it here, with a reason on rejection. Approval is
/// scoped to the region the admin manages: the server enforces it in the
/// decide path (`_offer_exec_approve` / `_offer_exec_publish` check the
/// `OFFER_APPROVE` / `OFFER_PUBLISH` grant for the merchant's region).
///
/// Data note: this page reads the existing `approval_requests` queue
/// (`pendingApprovalsProvider`) and decides through the existing
/// `decide_approval_request` RPC. The rows appear once the offers-approval
/// migration lands (merchant create files an `offer_approve` request and
/// starts the offer pending + inactive); see `DATA_VERDICT.md` and
/// `migration-proposal/`.
class AdminOffersApprovalPage extends ConsumerStatefulWidget {
  const AdminOffersApprovalPage({super.key});

  @override
  ConsumerState<AdminOffersApprovalPage> createState() =>
      _AdminOffersApprovalPageState();
}

class _AdminOffersApprovalPageState
    extends ConsumerState<AdminOffersApprovalPage> {
  String? _processingId;
  String _filter = 'all';

  String _typeLabel(AppLocalizations l10n, String type) {
    return switch (type) {
      'offer_approve' => l10n.reqTypeOfferApprove,
      'offer_publish' => l10n.reqTypeOfferPublish,
      _ => type,
    };
  }

  Future<void> _decide(
    Map<String, dynamic> request, {
    required bool approve,
  }) async {
    final l10n = AppLocalizations.of(context);
    final requestId = request['id'] as String;
    String? reason;

    if (!approve) {
      reason = await showDialog<String>(
        context: context,
        builder: (ctx) {
          final controller = TextEditingController();
          return AlertDialog(
            title: Text(l10n.rejectRequest),
            content: TextField(
              controller: controller,
              decoration: InputDecoration(
                labelText: '${l10n.reason} *',
                hintText: l10n.rejectionReasonHint,
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppSpacing.radiusLg),
                  ),
                ),
              ),
              maxLines: 3,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(l10n.cancel),
              ),
              TextButton(
                onPressed: () {
                  if (controller.text.trim().isEmpty) return;
                  Navigator.of(ctx).pop(controller.text.trim());
                },
                child: Text(l10n.confirm),
              ),
            ],
          );
        },
      );
      if (reason == null || !mounted) return;
    }

    final confirmed = await ConfirmDialog.show(
      context,
      title: l10n.approvalRequest,
      message: approve
          ? l10n.approvalConfirmApprove
          : '${l10n.approvalConfirmReject} — $reason',
      confirmLabel: approve ? l10n.approveRequest : l10n.rejectRequest,
      isDestructive: !approve,
    );
    if (!confirmed || !mounted) return;

    setState(() => _processingId = requestId);
    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'decide_approval_request',
        params: {
          'p_request_id': requestId,
          'p_decision': approve ? 'approve' : 'reject',
          'p_reason': approve ? null : reason,
        },
      );
      if (mounted) {
        ref.invalidate(pendingApprovalsProvider);
        context.showAppSnackBar(
          approve ? l10n.approvalRequestApproved : l10n.approvalRequestRejected,
        );
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _processingId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final approvalsAsync = ref.watch(pendingApprovalsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminOffersApproval),
        // Title style based on the theme entry, NOT the theme's AppBar
        // titleTextStyle (bare AppTextStyles token, no fontFamily —
        // replaces the ambient style, renders tofu in tests; P3 lesson,
        // P5 rework).
        titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        ),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(pendingApprovalsProvider),
          ),
        ],
      ),
      body: approvalsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: PremiumEmptyState(
              art: GenieKind.error,
              icon: Icons.error_outline_rounded,
              title: l10n.error,
              message: l10n.errorLoading,
              actionLabel: l10n.retry,
              onAction: () => ref.invalidate(pendingApprovalsProvider),
            ),
          ),
        ),
        data: (requests) {
          final offers = requests.where(isOfferApprovalRequest).toList();
          final visible = _filter == 'all'
              ? offers
              : offers.where((r) => r['request_type'] == _filter).toList();

          if (offers.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: PremiumEmptyState(
                  art: GenieKind.verifyPending,
                  icon: Icons.fact_check_outlined,
                  title: l10n.adminOffersApproval,
                  message: l10n.noOfferApprovals,
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              _GradientHeader(
                title: l10n.adminOffersApproval,
                subtitle: '${offers.length} • ${l10n.offerAwaitingApproval}',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  _FilterChip(
                    label: l10n.all,
                    selected: _filter == 'all',
                    onSelected: () => setState(() => _filter = 'all'),
                  ),
                  _FilterChip(
                    label: l10n.reqTypeOfferApprove,
                    selected: _filter == 'offer_approve',
                    onSelected: () => setState(() => _filter = 'offer_approve'),
                  ),
                  _FilterChip(
                    label: l10n.reqTypeOfferPublish,
                    selected: _filter == 'offer_publish',
                    onSelected: () => setState(() => _filter = 'offer_publish'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < visible.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _buildOfferCard(context, l10n, lang, visible[i]),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildOfferCard(
    BuildContext context,
    AppLocalizations l10n,
    String lang,
    Map<String, dynamic> request,
  ) {
    final isProcessing = _processingId == request['id'];
    final type = request['request_type'] as String? ?? '';
    final title = offerRequestTitle(request);
    final merchantName = offerRequestMerchantName(request);
    final regionId = offerRequestRegionId(request);
    final regionName = offerRequestRegionName(request, lang);
    final payload = request['payload'];
    final isNational = payload is Map && payload['is_national'] == true;

    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: AppSpacing.radiusCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.brandPurple.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusXxl),
                  ),
                  child: Text(
                    _typeLabel(l10n, type),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: AppColors.brandPurple,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _formatDate(request['created_at'] as String?),
                maxLines: 1,
                style: AppTextStyles.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: AppTextStyles.titleMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(
                Icons.storefront_outlined,
                size: 16,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  merchantName ?? l10n.merchant,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              if (regionName != null || regionId != null)
                _RegionChip(
                  regionId: regionId,
                  fallbackName: regionName,
                  lang: lang,
                )
              else if (isNational)
                _ScopeChip(label: l10n.allEgypt, icon: Icons.public_rounded),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.warningLight.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppSpacing.radiusXxl),
            ),
            child: Text(
              l10n.offerAwaitingApproval,
              style: AppTextStyles.labelMedium.copyWith(
                color: AppColors.warningTextLight,
              ),
            ),
          ),
          if (request['reason'] != null &&
              (request['reason'] as String).isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '${l10n.reason}: ${request['reason']}',
              style: AppTextStyles.bodySmall,
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: isProcessing
                      ? null
                      : () => _decide(request, approve: false),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: Text(
                    l10n.rejectRequest,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: isProcessing
                      ? null
                      : () => _decide(request, approve: true),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: isProcessing
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          l10n.approveRequest,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatDate(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final date = DateTime.tryParse(iso)?.toLocal();
    if (date == null) return iso;
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}

/// Region chip: payload name when filed, else resolved by id, else short id.
class _RegionChip extends ConsumerWidget {
  const _RegionChip({
    required this.regionId,
    required this.fallbackName,
    required this.lang,
  });

  final String? regionId;
  final String? fallbackName;
  final String lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final direct = fallbackName;
    if (direct != null) {
      return _ScopeChip(label: direct, icon: Icons.location_on_outlined);
    }
    final id = regionId;
    if (id == null) return const SizedBox.shrink();
    final regionAsync = ref.watch(regionByIdProvider(id));
    final label =
        regionAsync.asData?.value?.displayName(lang) ??
        (id.length > 8 ? id.substring(0, 8) : id);
    return _ScopeChip(label: label, icon: Icons.location_on_outlined);
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.infoLight.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.radiusXxl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.infoLight),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTextStyles.labelMedium.copyWith(
              color: AppColors.infoLight,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      // Theme-based: ChoiceChip's labelStyle replaces the ambient style,
      // so the bare token would drop Cairo (P3 lesson — same trap as
      // AppBar.titleTextStyle / TabBar.labelStyle / TextField.style).
      labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: selected ? AppColors.brandPurple : AppColors.textMuted,
      ),
      selected: selected,
      selectedColor: AppColors.brandPurple.withValues(alpha: 0.15),
      side: BorderSide(
        color: selected ? AppColors.brandPurple : AppColors.borderSubtle,
      ),
      onSelected: (_) => onSelected(),
    );
  }
}

/// Brand-purple gradient header (SPEC §6: `#5B3DF0 → #8B5CF6`, small font).
class _GradientHeader extends StatelessWidget {
  const _GradientHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.brandGradientStart, AppColors.brandGradientEnd],
        ),
        borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTextStyles.titleLarge.copyWith(
              color: AppColors.surfaceLight,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.surfaceLight,
            ),
          ),
        ],
      ),
    );
  }
}
