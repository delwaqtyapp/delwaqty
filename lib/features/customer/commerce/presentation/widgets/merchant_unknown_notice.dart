import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The shop cannot be confirmed right now, with a retry.
///
/// One rendering for the merchant guards' unknown state, wherever they are
/// read: a lookup that failed is not a closed shop, so this says so and offers
/// the retry instead of sending the customer away from a shop that may be
/// trading. It retries all three guards at once - they are one lookup of one
/// merchant, and a customer should not have to press retry three times.
class MerchantUnknownNotice extends ConsumerWidget {
  const MerchantUnknownNotice({super.key, required this.merchantId});

  final String merchantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.merchantUnknownTitle,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          TextButton(
            onPressed: () {
              ref.invalidate(merchantOpenStatusProvider(merchantId));
              ref.invalidate(cartMerchantMinOrderProvider(merchantId));
              ref.invalidate(cartMerchantDeliveryMinutesProvider(merchantId));
            },
            child: Text(l10n.merchantUnknownRetry),
          ),
        ],
      ),
    );
  }
}
