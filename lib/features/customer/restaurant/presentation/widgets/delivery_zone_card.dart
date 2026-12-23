import 'package:flutter/material.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/shared/widgets/inline_retry_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/utils/money_format.dart';

/// Zones the customer may be shown: active ones only. A closed zone is
/// not available delivery and must never render as if it were; the
/// server (create_order) remains the only reach decision.
final deliveryZonesProvider = FutureProvider.family<List<DeliveryZone>, String>(
  (ref, merchantId) async {
    final repo = ref.watch(deliveryZoneRepositoryProvider);
    final zones = await repo.getZones(merchantId);
    return zones.where((zone) => zone.isActive).toList();
  },
);

class DeliveryZoneCard extends ConsumerWidget {
  const DeliveryZoneCard({super.key, required this.merchantId});

  final String merchantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final zonesAsync = ref.watch(deliveryZonesProvider(merchantId));

    return zonesAsync.when(
      data: (zones) {
        // No active zones is not "delivery unavailable": the server
        // still delivers under its fallback reach, and the fee and
        // time the customer decides on are shown at checkout before
        // the order is confirmed (the 1383 quote). The banner says
        // exactly that and claims no figure of its own. It renders
        // only on a successful empty fetch: a failed fetch stays
        // silent below rather than claiming an availability nobody
        // verified.
        if (zones.isEmpty) {
          return DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.5,
              ),
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.local_shipping_outlined,
                    size: 18,
                    color: theme.colorScheme.primaryForeground,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.deliveryAvailableFeeAtCheckout,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.5,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: zones.map((zone) {
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            zone.name,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${zone.radiusKm.toStringAsFixed(1)} ${l10n.km}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          zone.deliveryFee == 0
                              ? l10n.freeDelivery
                              : '${formatMoney(zone.deliveryFee)} ${l10n.egp}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: zone.deliveryFee == 0
                                ? AppColors.successLight
                                : null,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          l10n.estimatedDeliveryTime(zone.estimatedMinutes),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        );
      },
      loading: () => const SizedBox(height: 60),
      // Whether an address is inside a delivery zone is the answer to "can I
      // order at all"; hiding the failure behind an empty box answers nothing.
      error: (error, _) => InlineRetryNotice(
        message: appErrorMessage(AppLocalizations.of(context), error),
        onRetry: () => ref.invalidate(deliveryZonesProvider(merchantId)),
      ),
    );
  }
}
