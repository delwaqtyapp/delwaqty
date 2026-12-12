import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/provider/financial/data/merchant_penalties_api.dart';
import 'package:delwaqty/features/provider/financial/presentation/providers/merchant_penalty_providers.dart';
import 'package:delwaqty/features/provider/financial/presentation/widgets/merchant_penalty_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';

/// Merchant fines list: every captain-arrival cancellation fine with its
/// state, the ack countdown, and confirm/object decisions.
class MerchantPenaltiesPage extends ConsumerWidget {
  const MerchantPenaltiesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final penalties = ref.watch(merchantPenaltiesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.merchantPenaltiesTitle),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(merchantPenaltiesProvider),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(merchantPenaltiesProvider),
        child: penalties.when(
          loading: () => ListView(
            padding: const EdgeInsets.all(16),
            children: const [
              ShimmerCard(height: 120),
              SizedBox(height: 12),
              ShimmerCard(height: 120),
            ],
          ),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline_rounded,
                title: l10n.error,
                message: appErrorText(context, e),
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(merchantPenaltiesProvider),
              ),
            ],
          ),
          data: (list) {
            if (list.isEmpty) {
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  PremiumEmptyState(
                    art: GenieKind.verifyApproved,
                    icon: Icons.verified_outlined,
                    title: l10n.merchantPenaltiesEmpty,
                    message: l10n.merchantPenaltiesEmptyHint,
                  ),
                ],
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
              children: [
                Text(
                  l10n.merchantPenaltiesSubtitle,
                  style: AppTextStyles.bodyMedium,
                ),
                const SizedBox(height: 12),
                ...list.map(
                  (penalty) => MerchantPenaltyCard(
                    penalty: penalty,
                    onAck: (p) async {
                      final result = await ref
                          .read(merchantPenaltiesApiProvider)
                          .acknowledge(p.id);
                      ref.invalidate(merchantPenaltiesProvider);
                      return result;
                    },
                    onObject: (p, note) async {
                      final result = await ref
                          .read(merchantPenaltiesApiProvider)
                          .object(p.id, note: note);
                      ref.invalidate(merchantPenaltiesProvider);
                      return result;
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
