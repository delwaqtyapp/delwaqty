import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/escalation/presentation/escalation_providers.dart';
import 'package:delwaqty/features/admin/escalation/domain/entities/tamper_alert.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class AdminTamperAlertsPage extends ConsumerWidget {
  const AdminTamperAlertsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final clientPricedAsync = ref.watch(clientPricedAlertsProvider);

    return Scaffold(
      appBar: adminGlassAppBar(context, title: l10n.tamperAlertsTitle),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          GlassCard(
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.d8),
                  decoration: BoxDecoration(
                    color: AppColors.errorLight.withValues(alpha: 0.12),
                    borderRadius: AppSpacing.borderRadiusMd,
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.errorLight,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AppSpacing.d12),
                Expanded(
                  child: Text(
                    l10n.clientPricedSection,
                    style: AppTextStyles.titleSmall.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.d12),
          clientPricedAsync.when(
            loading: () => const Center(child: AppLoaderCircular()),
            error: (e, _) => PremiumEmptyState(
              art: GenieKind.error,
              icon: Icons.error_outline,
              title: l10n.error,
              message: appErrorText(context, e),
            ),
            data: (alerts) => alerts.isEmpty
                ? PremiumEmptyState(
                    art: GenieKind.verifyApproved,
                    icon: Icons.verified_outlined,
                    title: l10n.noTamperSignals,
                    message: '',
                  )
                : Column(
                    children: [
                      for (final alert in alerts)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _ClientPricedTile(alert: alert, l10n: l10n),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _ClientPricedTile extends StatelessWidget {
  const _ClientPricedTile({required this.alert, required this.l10n});
  final ClientPricedAlert alert;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    // Compute the percent from the same two numbers shown in the row
    // so the admin never sees contradictory figures.
    final ratio = alert.totalLines > 0
        ? alert.clientPricedLines / alert.totalLines
        : alert.clientPricedRatio;
    final pct = (ratio * 100).toStringAsFixed(1);
    // The percent IS the severity signal: half or more client-priced lines
    // reads as a severe alert, anything above zero as a warning.
    final severityColor = ratio >= 0.5
        ? AppColors.errorLight
        : AppColors.warningLight;
    return GlassCard(
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.d8),
            decoration: BoxDecoration(
              color: severityColor.withValues(alpha: 0.12),
              borderRadius: AppSpacing.borderRadiusMd,
            ),
            child: Icon(
              Icons.point_of_sale_rounded,
              color: severityColor,
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpacing.d12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alert.merchantName,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  // Generated signature is (lines, pct, total).
                  l10n.clientPricedRatioLabel(
                    alert.clientPricedLines,
                    pct,
                    alert.totalLines,
                  ),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.d8),
          AdminStatusChip(
            label: '$pct%',
            color: severityColor,
            icon: Icons.warning_amber_rounded,
          ),
        ],
      ),
    );
  }
}
