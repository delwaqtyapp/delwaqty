import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';

import 'sidebar_theme.dart';

class SidebarHeader extends StatelessWidget {
  const SidebarHeader({
    super.key,
    required this.userName,
    this.userEmail,
    this.avatarInitial,
    this.avatarUrl,
    this.roleBadge,
    this.isVerified = false,
    this.onEditProfile,
    this.walletBalance,
    this.membershipLevel,
  });

  final String userName;
  final String? userEmail;
  final String? avatarInitial;
  final String? avatarUrl;
  final String? roleBadge;
  final bool isVerified;
  final VoidCallback? onEditProfile;
  final String? walletBalance;
  final String? membershipLevel;

  @override
  Widget build(BuildContext context) {
    final st = Theme.of(context).extension<SidebarTheme>()!;
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(AppSpacing.radiusCard),
          topRight: Radius.circular(AppSpacing.radiusCard),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Stack(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [cs.primary, cs.tertiary],
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                      ),
                      borderRadius: AppSpacing.borderRadiusLg,
                      boxShadow: [
                        BoxShadow(
                          color: cs.primary.withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: AppSpacing.borderRadiusLg,
                      child: (avatarUrl != null && avatarUrl!.isNotEmpty)
                          ? Image.network(
                              avatarUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Center(
                                child: Text(
                                  avatarInitial ??
                                      (userName.isNotEmpty
                                          ? userName[0].toUpperCase()
                                          : 'U'),
                                  style: AppTextStyles.titleMedium.copyWith(
                                    color: cs.onPrimary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            )
                          : Center(
                              child: Text(
                                avatarInitial ??
                                    (userName.isNotEmpty
                                        ? userName[0].toUpperCase()
                                        : 'U'),
                                style: AppTextStyles.titleMedium.copyWith(
                                  color: cs.onPrimary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                    ),
                  ),
                  if (isVerified)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: AppColors.successLight,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: st.cardGradientTop,
                            width: 2,
                          ),
                        ),
                        child: const Icon(
                          Icons.verified_rounded,
                          size: 9,
                          color: Colors.white,
                        ),
                      ),
                    )
                  else
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: AppColors.successLight,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: st.cardGradientTop,
                            width: 2.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      userName,
                      style: AppTextStyles.titleSmall.copyWith(
                        color: st.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (userEmail != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        userEmail!,
                        style: AppTextStyles.labelSmall.copyWith(
                          color: st.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (onEditProfile != null)
                GestureDetector(
                  onTap: onEditProfile,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: st.quickSettingsBackground,
                      borderRadius: AppSpacing.borderRadiusMd,
                    ),
                    child: Icon(
                      Icons.edit_rounded,
                      size: 14,
                      color: st.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
          if (roleBadge != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    cs.primary.withValues(alpha: 0.15),
                    cs.tertiary.withValues(alpha: 0.15),
                  ],
                ),
                borderRadius: AppSpacing.borderRadiusMd,
                border: Border.all(
                  color: cs.primary.withValues(alpha: 0.2),
                  width: 0.5,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified_rounded, size: 11, color: cs.primary),
                  const SizedBox(width: 4),
                  Text(
                    roleBadge!,
                    style: AppTextStyles.labelXSmall.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (walletBalance != null || membershipLevel != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (walletBalance != null)
                  _InfoChip(
                    icon: Icons.account_balance_wallet_rounded,
                    label: walletBalance!,
                    st: st,
                  ),
                if (walletBalance != null && membershipLevel != null)
                  const SizedBox(width: 8),
                if (membershipLevel != null)
                  _InfoChip(
                    icon: Icons.diamond_rounded,
                    label: membershipLevel!,
                    st: st,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label, required this.st});

  final IconData icon;
  final String label;
  final SidebarTheme st;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: st.quickSettingsBackground,
        borderRadius: AppSpacing.borderRadiusMd,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: st.textSecondary),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTextStyles.labelSmall.copyWith(color: st.textSecondary),
          ),
        ],
      ),
    );
  }
}
