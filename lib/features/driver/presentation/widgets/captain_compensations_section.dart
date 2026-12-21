import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/features/driver/data/captain_penalty_claims_api.dart';
import 'package:delwaqty/features/driver/domain/entities/captain_penalty_claim.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';

/// Localized (label, color) for a claim state, in the captain's words.
(String, Color) captainClaimStateStyle(AppLocalizations l10n, String state) {
  switch (state) {
    case 'pending_ack':
      return (l10n.capStatePendingAck, AppColors.warningLight);
    case 'disputed':
      return (l10n.capStateDisputed, AppColors.brandPurple);
    case 'escalated':
      return (l10n.capStateEscalated, AppColors.errorLight);
    case 'outstanding':
      return (l10n.capStateOutstanding, AppColors.warningLight);
    case 'executed':
    case 'collected':
      return (l10n.capStateExecuted, AppColors.successLight);
    case 'rejected':
      return (l10n.capStateRejected, AppColors.errorLight);
    case 'waived':
      return (l10n.capStateWaived, AppColors.warningLight);
    default:
      return (state, AppColors.warningLight);
  }
}

String _formatDate(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)}';
}

/// Captain-arrival cancellation compensations on the earnings page:
/// each claim's captain share and where it stands (waiting for the
/// merchant, under admin review, executed, rejected).
class CaptainCompensationsSection extends ConsumerWidget {
  const CaptainCompensationsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final claimsAsync = ref.watch(captainPenaltyClaimsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Text(
          l10n.captainCompensationsTitle,
          style: AppTextStyles.titleMedium.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        claimsAsync.when(
          loading: () =>
              const Center(child: GenieLoader(kind: GenieKind.loaderBox)),
          error: (e, _) => Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(appErrorText(context, e)),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(captainPenaltyClaimsProvider),
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            ),
          ),
          data: (claims) {
            if (claims.isEmpty) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    l10n.captainCompensationsEmpty,
                    style: AppTextStyles.bodyMedium,
                  ),
                ),
              );
            }
            return Column(
              children: claims
                  .map((c) => _ClaimTile(claim: c))
                  .toList(growable: false),
            );
          },
        ),
      ],
    );
  }
}

class _ClaimTile extends StatelessWidget {
  const _ClaimTile({required this.claim});

  final CaptainPenaltyClaim claim;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (stateLabel, stateColor) = captainClaimStateStyle(l10n, claim.state);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: stateColor.withValues(alpha: 0.12),
                  child: Icon(Icons.handshake_outlined, color: stateColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.mpOrderLabel(claim.orderId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _formatDate(claim.createdAt),
                        style: AppTextStyles.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // The amount reads as money received only once it is:
                  // credited states carry the green '+', a claim still
                  // waiting or refused must not.
                  Text(
                    claim.state == 'executed' || claim.state == 'collected'
                        ? '+${l10n.amountWithCurrency(formatMoney(claim.amount, currency: claim.currency), claim.currency)}'
                        : l10n.amountWithCurrency(
                            formatMoney(claim.amount, currency: claim.currency),
                            claim.currency,
                          ),
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.bold,
                      color:
                          claim.state == 'executed' ||
                              claim.state == 'collected'
                          ? AppColors.successLight
                          : stateColor,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: stateColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      stateLabel,
                      style: AppTextStyles.labelMedium.copyWith(
                        color: stateColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
