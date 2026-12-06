import 'package:delwaqty/features/admin/financial/presentation/widgets/admin_action_buttons.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_payouts_page.dart'
    show payoutStatusLabel;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// One merchant payout request, as data in and callbacks out.
///
/// It takes the row map the RPC returns and nothing else: no API, no state, no
/// provider. That is deliberate. A row that can only be built by a screen that
/// loads its own data can only ever be rendered in its loading or error state,
/// so nobody can look at the row before it ships. With the row as a widget, a
/// fixture renders it at any width and text scale - see
/// docs/FLUTTER_RENDER_HARNESS.md.
class AdminPayoutRequestCard extends StatelessWidget {
  const AdminPayoutRequestCard({
    super.key,
    required this.row,
    this.onApprove,
    this.onReject,
    this.onMarkPaid,
    this.onReverse,
  });

  final Map<String, dynamic> row;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onMarkPaid;
  final VoidCallback? onReverse;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final status = row['status'] as String? ?? 'pending';
    final reason = row['rejection_reason'] as String?;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              // FSI/PDI isolates keep the Arabic name and the amount from
              // reordering each other in mixed-direction (EN) layouts.
              '\u2068${(row['merchant_name'] as String?) ?? ''}\u2069 - \u2068${l10n.amountWithCurrency((row['amount'] as num).toStringAsFixed(2), l10n.currencySymbol)}\u2069',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              '${l10n.balance}: ${l10n.amountWithCurrency((row['merchant_balance'] as num).toStringAsFixed(2), l10n.currencySymbol)} · ${payoutStatusLabel(l10n, status)}',
            ),
            // region_unassigned: the shop has no finance region, so
            // admin_review_payout refuses every reviewer but the owner with
            // MERCHANT_NO_FINANCE_REGION, whatever the admin's level (the gate
            // arrives with the merchant finance region migration, #948). The
            // row states the fact and the consequence, and it is plain text: a
            // Chip on a money screen reads as something to tap, and there is
            // nothing here to tap.
            //
            // Only while the approve action is live: on a paid or reversed row
            // "only the owner can approve this" describes an action that no
            // longer exists, so the notice would be noise on settled money.
            if (row['region_unassigned'] == true && status == 'pending') ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.location_off_outlined,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.adminPayoutRegionUnassigned,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.adminPayoutRegionUnassignedConsequence,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            if (reason != null && reason.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                reason,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (status == 'pending')
              AdminActionButtons(
                buttons: [
                  OutlinedButton(
                    onPressed: onApprove,
                    child: adminActionLabel(l10n.approve),
                  ),
                  OutlinedButton(
                    onPressed: onReject,
                    child: adminActionLabel(l10n.reject),
                  ),
                ],
              )
            else if (status == 'approved')
              AdminActionButtons(
                buttons: [
                  FilledButton(
                    onPressed: onMarkPaid,
                    child: adminActionLabel(l10n.adminPayoutMarkPaid),
                  ),
                  OutlinedButton(
                    onPressed: onReverse,
                    child: adminActionLabel(l10n.adminPayoutReverse),
                  ),
                ],
              )
            else if (status == 'paid')
              AdminActionButtons(
                buttons: [
                  OutlinedButton(
                    onPressed: onReverse,
                    child: adminActionLabel(l10n.adminPayoutReverse),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
