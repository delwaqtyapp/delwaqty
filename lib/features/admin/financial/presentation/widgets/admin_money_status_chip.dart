import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:flutter/material.dart';

/// Status colour for an admin money-queue status (P2 redesign).
///
/// Dark-aware: the light variants keep 4.5:1+ on the 14% tint; the dark
/// variants are the matching dark-theme tokens. `pending` uses the brand
/// purple so an undecided queue item reads as "needs action", not as
/// informational.
Color moneyStatusColor(BuildContext context, String status) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  switch (status) {
    case 'approved':
    case 'settled':
    case 'paid':
      return dark ? AppColors.successDark : AppColors.successLight;
    case 'rejected':
    case 'cancelled':
      return Theme.of(context).colorScheme.error;
    case 'under_review':
    case 'reversed':
      return dark ? AppColors.warningDark : AppColors.warningTextLight;
    case 'collected':
      return dark ? AppColors.infoDark : AppColors.infoLight;
    default:
      return dark ? AppColors.brandViolet : AppColors.brandPurple;
  }
}

/// Non-interactive status pill for admin money-queue cards.
///
/// A tinted badge, visually distinct from the tappable filter chips above
/// the list. Same semantics as the old inline status containers, only the
/// presentation is unified: GlassCard radius 24 on the card, pill radius
/// here, `AppTextStyles` / `AppColors` only.
class MoneyStatusChip extends StatelessWidget {
  const MoneyStatusChip({super.key, required this.label, required this.status});

  final String label;
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = moneyStatusColor(context, status);
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppSpacing.borderRadiusPill,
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
