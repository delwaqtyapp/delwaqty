import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:flutter/material.dart';

/// Shared glass header pieces for the P3 admin-ops redesign (SPEC §6).
///
/// One visual language across every ops screen: brand-purple gradient,
/// radius 24, small Arabic-first type, tokens only. Web pages (no AppBar
/// of their own — they live inside the admin web shell) use
/// [AdminGlassHeader]; mobile Scaffold pages use [adminGlassAppBar].
/// Status / role / priority / severity chips use the existing shared
/// [AdminStatusChip] from `admin_states.dart` — same label/color/icon
/// API, one pill style across every admin surface.
///
/// New file, P3 package only; no other package owns it.
class AdminGlassHeader extends StatelessWidget {
  const AdminGlassHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.actions,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final titleBlock = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Container(
            padding: const EdgeInsets.all(AppSpacing.d8),
            decoration: BoxDecoration(
              color: onPrimary.withValues(alpha: 0.18),
              borderRadius: AppSpacing.borderRadiusMd,
            ),
            child: Icon(icon, color: onPrimary, size: 20),
          ),
          const SizedBox(width: AppSpacing.d12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.titleMedium.copyWith(
                  color: onPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: AppSpacing.d4),
                Text(
                  subtitle!,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: onPrimary.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    final hasActions = actions != null && actions!.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.d16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.brandGradientStart, AppColors.brandGradientEnd],
        ),
        borderRadius: AppSpacing.borderRadiusCard,
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowBrand,
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (hasActions && constraints.maxWidth < 480) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleBlock,
                const SizedBox(height: AppSpacing.d12),
                Wrap(spacing: 8, runSpacing: 8, children: actions!),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: titleBlock),
              if (hasActions) ...[
                const SizedBox(width: AppSpacing.d16),
                ...actions!,
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Brand-gradient AppBar for the mobile ops screens. Same gradient and
/// type as [AdminGlassHeader]; the title stays small and Arabic-first.
AppBar adminGlassAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
  Widget? leading,
  PreferredSizeWidget? bottom,
}) {
  final onPrimary = Theme.of(context).colorScheme.onPrimary;
  return AppBar(
    backgroundColor: AppColors.brandPurple,
    foregroundColor: onPrimary,
    elevation: 0,
    scrolledUnderElevation: 0,
    // Base the title on the theme's titleMedium, NOT on the bare token:
    // AppBar's titleTextStyle REPLACES the ambient DefaultTextStyle, so a
    // token style (no fontFamily) would drop the Cairo family and render
    // tofu in tests / the wrong font on device. The theme entry is the
    // same token merged over the Cairo base (AppTextStyles.toTextTheme).
    titleTextStyle: Theme.of(context).textTheme.titleMedium
        ?.copyWith(color: onPrimary, fontWeight: FontWeight.w700),
    flexibleSpace: Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.brandGradientStart, AppColors.brandGradientEnd],
        ),
      ),
    ),
    title: Text(title),
    actions: actions,
    leading: leading,
    bottom: bottom,
  );
}
