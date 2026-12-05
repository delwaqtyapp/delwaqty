import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/managed_campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/presentation/campaign_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Displays a signed thumbnail for a campaign banner image path.
///
/// A missing image shows a neutral brand-tinted glass placeholder, never a
/// flat grey tile and never an emoji.
class CampaignBannerThumbnail extends ConsumerWidget {
  const CampaignBannerThumbnail({
    super.key,
    required this.imagePath,
    this.width = 72,
    this.height = 56,
  });

  final String? imagePath;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = imagePath;
    if (path == null || path.isEmpty) {
      return _placeholder(context);
    }

    final urlAsync = ref.watch(campaignMediaUrlProvider(path));
    return urlAsync.when(
      data: (url) {
        if (url == null || url.isEmpty) return _placeholder(context);
        return ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          child: Image.network(
            url,
            width: width,
            height: height,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _placeholder(context),
          ),
        );
      },
      loading: () => _placeholder(context),
      error: (_, _) => _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.brandPurple.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: AppColors.brandPurple.withValues(alpha: 0.25),
        ),
      ),
      child: const Icon(
        Icons.view_carousel_rounded,
        color: AppColors.brandPurple,
      ),
    );
  }
}

/// Colored status badge for a [CampaignStatus].
class CampaignStatusBadge extends StatelessWidget {
  const CampaignStatusBadge({super.key, required this.status});

  final CampaignStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (label, color) = _style(l10n, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppSpacing.radiusXxl),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: AppTextStyles.labelMedium.copyWith(color: color),
      ),
    );
  }

  (String, Color) _style(AppLocalizations l10n, CampaignStatus status) {
    switch (status) {
      case CampaignStatus.published:
        return (l10n.active, AppColors.successLight);
      case CampaignStatus.pendingReview:
        return (l10n.pendingReview, AppColors.warningTextLight);
      case CampaignStatus.paused:
        return (l10n.inactive, AppColors.warningLight);
      case CampaignStatus.approved:
        return (l10n.statusApproved, AppColors.infoLight);
      case CampaignStatus.rejected:
      case CampaignStatus.cancelled:
        return (
          status == CampaignStatus.rejected ? l10n.rejected : l10n.cancelled,
          AppColors.errorLight,
        );
      case CampaignStatus.draft:
        return (l10n.draft, AppColors.textMuted);
      case CampaignStatus.scheduled:
      case CampaignStatus.expired:
      case CampaignStatus.archived:
        return (status.dbName, AppColors.textMuted);
    }
  }
}

/// Target scope badge showing either "All Egypt" or the target governorate name.
class CampaignScopeBadge extends StatelessWidget {
  const CampaignScopeBadge({super.key, required this.campaign});

  final ManagedCampaign campaign;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final label = campaign.isNational
        ? l10n.allEgypt
        : (campaign.localizedRegionName(lang) ?? l10n.specificGovernorate);
    final color = campaign.isNational
        ? AppColors.brandPurple
        : AppColors.infoLight;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.radiusXxl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            campaign.isNational
                ? Icons.public_rounded
                : Icons.location_on_outlined,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(label, style: AppTextStyles.labelMedium.copyWith(color: color)),
        ],
      ),
    );
  }
}
