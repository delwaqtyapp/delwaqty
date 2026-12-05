import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/managed_campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/presentation/campaign_providers.dart';
import 'package:delwaqty/features/_shared/campaigns/presentation/widgets/banner_form_sheet.dart';
import 'package:delwaqty/features/_shared/campaigns/presentation/widgets/campaign_management_widgets.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// The pending `campaign_approve` approval request for [campaignId], if any.
///
/// Pure helper (unit-tested): a campaign in `pending_review` always has a
/// request filed by `campaign_submit` (provider submit or admin self-submit);
/// the request id is what `decide_approval_request` needs. The match accepts
/// either the request's `entity_id` or the `campaign_id` inside its payload.
Map<String, dynamic>? pendingCampaignApprovalRequest(
  List<Map<String, dynamic>> requests,
  String campaignId,
) {
  for (final request in requests) {
    if (request['request_type'] != 'campaign_approve') continue;
    if (request['state'] != 'pending') continue;
    final entityId = request['entity_id'] as String?;
    final payload = request['payload'];
    final payloadCampaignId = payload is Map
        ? payload['campaign_id'] as String?
        : null;
    if (entityId == campaignId || payloadCampaignId == campaignId) {
      return request;
    }
  }
  return null;
}

/// Banners manager (SPEC §3.2, mockup screen 5).
///
/// Banner presentation rebuilt to the unified design (GlassCard 24, gradient
/// header, real images, small-font Arabic). A banner that has not passed
/// approval is never shown to customers — server-enforced:
/// `get_active_campaigns` returns only `status = 'published'` (migration
/// 674). Provider-submitted banners arrive here as `pending_review`; the
/// admin approves or rejects them here (approve / reject with reason) via the
/// existing `decide_approval_request` RPC, which enforces the region scope
/// (`campaign_targets_authorized`) and requires a reason for rejection.
class AdminCampaignsPage extends ConsumerStatefulWidget {
  const AdminCampaignsPage({super.key});

  @override
  ConsumerState<AdminCampaignsPage> createState() => _AdminCampaignsPageState();
}

class _AdminCampaignsPageState extends ConsumerState<AdminCampaignsPage> {
  String? _busyCampaignId;

  Future<void> _openCreateSheet() async {
    final l10n = AppLocalizations.of(context);
    final created = await BannerFormSheet.show(
      context,
      submitLabel: l10n.publishNow,
      confirmTitle: l10n.publishNow,
      confirmMessage: l10n.createBanner,
      successMessage: l10n.bannerPublished,
      onSubmit:
          ({
            required titleAr,
            titleEn,
            subtitleAr,
            subtitleEn,
            regionId,
            imageBytes,
            imageExtension = 'jpg',
            startsAt,
            endsAt,
          }) async {
            await ref
                .read(campaignManagementProvider)
                .createAndPublishBanner(
                  titleAr: titleAr,
                  titleEn: titleEn,
                  subtitleAr: subtitleAr,
                  subtitleEn: subtitleEn,
                  regionId: regionId,
                  imageBytes: imageBytes,
                  imageExtension: imageExtension,
                  startsAt: startsAt,
                  endsAt: endsAt,
                );
          },
    );
    if (created) {
      ref.invalidate(adminCampaignsProvider);
      ref.invalidate(activeCampaignsProvider);
    }
  }

  Future<void> _openEditSheet(ManagedCampaign campaign) async {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final updated = await BannerFormSheet.show(
      context,
      sheetTitle: l10n.editBanner,
      submitLabel: l10n.editBanner,
      confirmTitle: l10n.editBanner,
      confirmMessage: campaign.localizedTitle(lang),
      successMessage: l10n.bannerUpdated,
      initialTitleAr: campaign.nameAr,
      initialTitleEn: campaign.nameEn,
      initialSubtitleAr: campaign.subtitleAr,
      initialSubtitleEn: campaign.subtitleEn,
      initialRegionId: campaign.regionId,
      initialStartsAt: campaign.startsAt,
      initialEndsAt: campaign.endsAt,
      onSubmit:
          ({
            required titleAr,
            titleEn,
            subtitleAr,
            subtitleEn,
            regionId,
            imageBytes,
            imageExtension = 'jpg',
            startsAt,
            endsAt,
          }) async {
            await ref
                .read(campaignManagementProvider)
                .updateBanner(
                  campaignId: campaign.id,
                  titleAr: titleAr,
                  titleEn: titleEn,
                  subtitleAr: subtitleAr,
                  subtitleEn: subtitleEn,
                  regionId: regionId,
                  imageBytes: imageBytes,
                  imageExtension: imageExtension,
                  startsAt: startsAt,
                  endsAt: endsAt,
                );
          },
    );
    if (updated) {
      ref.invalidate(adminCampaignsProvider);
      ref.invalidate(activeCampaignsProvider);
    }
  }

  String _formatScheduleDate(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  Future<void> _runCampaignAction({
    required ManagedCampaign campaign,
    required String confirmTitle,
    required String confirmMessage,
    required String confirmLabel,
    bool isDestructive = false,
    required Future<void> Function() action,
  }) async {
    if (_busyCampaignId != null) return;
    final confirmed = await ConfirmDialog.show(
      context,
      title: confirmTitle,
      message: confirmMessage,
      confirmLabel: confirmLabel,
      isDestructive: isDestructive,
    );
    if (!confirmed || !mounted) return;

    setState(() => _busyCampaignId = campaign.id);
    try {
      await action();
      ref.invalidate(adminCampaignsProvider);
      ref.invalidate(activeCampaignsProvider);
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busyCampaignId = null);
    }
  }

  /// Approve or reject a `pending_review` campaign through the approval
  /// center's decision RPC (same RPC the approvals center uses). Rejection
  /// requires a reason; the server enforces the region scope and blocks
  /// self-decisions (non-owner).
  Future<void> _decideCampaign({
    required ManagedCampaign campaign,
    required Map<String, dynamic> request,
    required bool approve,
  }) async {
    if (_busyCampaignId != null) return;
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final title = campaign.localizedTitle(lang);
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
          ? '${l10n.approvalConfirmApprove} — $title'
          : '${l10n.approvalConfirmReject} — $reason',
      confirmLabel: approve ? l10n.approveRequest : l10n.rejectRequest,
      isDestructive: !approve,
    );
    if (!confirmed || !mounted) return;

    setState(() => _busyCampaignId = campaign.id);
    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'decide_approval_request',
        params: {
          'p_request_id': request['id'] as String,
          'p_decision': approve ? 'approve' : 'reject',
          'p_reason': approve ? null : reason,
        },
      );
      ref.invalidate(adminCampaignsProvider);
      ref.invalidate(activeCampaignsProvider);
      ref.invalidate(pendingApprovalsProvider);
      if (mounted) {
        context.showAppSnackBar(
          approve ? l10n.approvalRequestApproved : l10n.approvalRequestRejected,
        );
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busyCampaignId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final campaignsAsync = ref.watch(adminCampaignsProvider);
    final approvalsAsync = ref.watch(pendingApprovalsProvider);

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        title: Text(l10n.adminBannersTitle),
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
            tooltip: l10n.adminOffersApproval,
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: () => context.push('/admin/offers-approval'),
          ),
          IconButton(
            tooltip: l10n.refresh,
            onPressed: () => ref.invalidate(adminCampaignsProvider),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateSheet,
        icon: const Icon(Icons.add_rounded),
        label: Text(l10n.createBanner),
      ),
      body: campaignsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: PremiumEmptyState(
              art: GenieKind.error,
              icon: Icons.error_outline_rounded,
              title: l10n.error,
              message: appErrorText(context, e),
              actionLabel: l10n.retry,
              onAction: () => ref.invalidate(adminCampaignsProvider),
            ),
          ),
        ),
        data: (campaigns) {
          if (campaigns.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: PremiumEmptyState(
                  art: GenieKind.banners,
                  icon: Icons.view_carousel_outlined,
                  title: l10n.adminBannersTitle,
                  message: l10n.noResultsFound,
                  actionLabel: l10n.createBanner,
                  onAction: _openCreateSheet,
                ),
              ),
            );
          }

          final pendingRequests =
              approvalsAsync.asData?.value ?? const <Map<String, dynamic>>[];

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(adminCampaignsProvider);
              await ref.read(adminCampaignsProvider.future);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                _GradientHeader(
                  title: l10n.adminBannersTitle,
                  subtitle: '${campaigns.length} • ${l10n.viewOffersQueue}',
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < campaigns.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  _buildCampaignCard(
                    context,
                    campaigns[i],
                    pendingCampaignApprovalRequest(
                      pendingRequests,
                      campaigns[i].id,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCampaignCard(
    BuildContext context,
    ManagedCampaign campaign,
    Map<String, dynamic>? pendingRequest,
  ) {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final title = campaign.localizedTitle(lang);
    final subtitle = campaign.localizedSubtitle(lang);
    final isBusy = _busyCampaignId == campaign.id;
    final service = ref.read(campaignManagementProvider);

    final canReview =
        campaign.status == CampaignStatus.pendingReview &&
        pendingRequest != null;
    final canPublish =
        campaign.status == CampaignStatus.approved ||
        campaign.status == CampaignStatus.scheduled;
    final canPause = campaign.status == CampaignStatus.published;
    final canResume = campaign.status == CampaignStatus.paused;
    final canCancel =
        campaign.status == CampaignStatus.draft ||
        campaign.status == CampaignStatus.pendingReview ||
        campaign.status == CampaignStatus.approved ||
        campaign.status == CampaignStatus.scheduled;

    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: AppSpacing.radiusCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CampaignBannerThumbnail(imagePath: campaign.imagePath),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        CampaignStatusBadge(status: campaign.status),
                        CampaignScopeBadge(campaign: campaign),
                      ],
                    ),
                    if (campaign.startsAt != null ||
                        campaign.endsAt != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 14,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              [
                                if (campaign.startsAt != null)
                                  '${l10n.startDate}: ${_formatScheduleDate(campaign.startsAt!)}',
                                if (campaign.endsAt != null)
                                  '${l10n.endDate}: ${_formatScheduleDate(campaign.endsAt!)}',
                              ].join('  •  '),
                              style: AppTextStyles.bodySmall.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canReview)
                FilledButton.icon(
                  onPressed: isBusy
                      ? null
                      : () => _decideCampaign(
                          campaign: campaign,
                          request: pendingRequest!,
                          approve: true,
                        ),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(l10n.approveBanner),
                ),
              if (canReview)
                OutlinedButton.icon(
                  onPressed: isBusy
                      ? null
                      : () => _decideCampaign(
                          campaign: campaign,
                          request: pendingRequest!,
                          approve: false,
                        ),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: Text(l10n.rejectBanner),
                ),
              if (canPublish)
                FilledButton.icon(
                  onPressed: isBusy
                      ? null
                      : () => _runCampaignAction(
                          campaign: campaign,
                          confirmTitle: l10n.publishNow,
                          confirmMessage: title,
                          confirmLabel: l10n.publishNow,
                          action: () => service.publishCampaign(campaign.id),
                        ),
                  icon: const Icon(Icons.publish_rounded, size: 18),
                  label: Text(l10n.publishNow),
                ),
              if (canPause)
                OutlinedButton.icon(
                  onPressed: isBusy
                      ? null
                      : () => _runCampaignAction(
                          campaign: campaign,
                          confirmTitle: l10n.pauseBanner,
                          confirmMessage: title,
                          confirmLabel: l10n.pauseBanner,
                          action: () => service.pauseCampaign(campaign.id),
                        ),
                  icon: const Icon(Icons.pause_rounded, size: 18),
                  label: Text(l10n.pauseBanner),
                ),
              if (canResume)
                FilledButton.tonalIcon(
                  onPressed: isBusy
                      ? null
                      : () => _runCampaignAction(
                          campaign: campaign,
                          confirmTitle: l10n.resumeBanner,
                          confirmMessage: title,
                          confirmLabel: l10n.resumeBanner,
                          action: () => service.resumeCampaign(campaign.id),
                        ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(l10n.resumeBanner),
                ),
              OutlinedButton.icon(
                onPressed: isBusy ? null : () => _openEditSheet(campaign),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(l10n.edit),
              ),
              if (canCancel)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.errorLight,
                  ),
                  onPressed: isBusy
                      ? null
                      : () => _runCampaignAction(
                          campaign: campaign,
                          confirmTitle: l10n.cancel,
                          confirmMessage: title,
                          confirmLabel: l10n.cancel,
                          isDestructive: true,
                          action: () => service.cancelCampaign(campaign.id),
                        ),
                  icon: const Icon(Icons.cancel_outlined, size: 18),
                  label: Text(l10n.cancel),
                ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.errorLight,
                ),
                onPressed: isBusy
                    ? null
                    : () => _runCampaignAction(
                        campaign: campaign,
                        confirmTitle: l10n.deleteBanner,
                        confirmMessage: title,
                        confirmLabel: l10n.delete,
                        isDestructive: true,
                        action: () async {
                          await service.deleteBanner(
                            campaign.id,
                            imagePath: campaign.imagePath,
                          );
                          if (context.mounted) {
                            context.showAppSnackBar(l10n.bannerDeleted);
                          }
                        },
                      ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: Text(l10n.delete),
              ),
            ],
          ),
        ],
      ),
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
