import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/pharmacy_call.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/pharmacy_distance_text.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/providers/pharmacy_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_button.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';

/// One pharmacy, with the same number the directory card shows and the same
/// call action, so the counter is reachable whichever way the customer got
/// here.
class PharmacyPage extends ConsumerWidget {
  const PharmacyPage({required this.pharmacyId, super.key});

  final String pharmacyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final pharmacyAsync = ref.watch(pharmacyByIdProvider(pharmacyId));

    return Scaffold(
      appBar: AppBar(
        title: Text(pharmacyAsync.value?.name ?? l10n.pharmaciesTitle),
      ),
      body: pharmacyAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => ErrorState(
          title: l10n.pharmaciesErrorTitle,
          message: l10n.errorLoading,
          onRetry: () => ref.invalidate(pharmacyByIdProvider(pharmacyId)),
        ),
        data: (pharmacy) {
          if (pharmacy == null) {
            return AppEmptyState(
              icon: Icons.local_pharmacy_outlined,
              title: l10n.pharmacyNotFoundTitle,
              message: l10n.pharmacyNotFoundMessage,
            );
          }
          final origin = ref.watch(userLocationProvider).value;
          return _PharmacyBody(pharmacy: pharmacy, origin: origin);
        },
      ),
    );
  }
}

class _PharmacyBody extends StatelessWidget {
  const _PharmacyBody({required this.pharmacy, this.origin});

  final Pharmacy pharmacy;
  final UserLocation? origin;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final number = pharmacy.dialNumber;
    final address = pharmacy.address;
    final distance = _distanceKm();
    final distanceText = pharmacyDistanceText(context, distance);

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.d16),
      children: [
        Text(pharmacy.name, style: AppTextStyles.headlineSmall),
        const SizedBox(height: AppSpacing.d8),
        Wrap(
          spacing: AppSpacing.d12,
          runSpacing: AppSpacing.d4,
          children: [
            Text(
              pharmacy.isOpen ? l10n.openNow : l10n.closed,
              style: AppTextStyles.labelMedium.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (distanceText != null)
              Text(
                distanceText,
                style: AppTextStyles.labelMedium.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
        if (address != null && address.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.d8),
          Text(
            address,
            style: AppTextStyles.bodyMedium.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.d20),
        PremiumCard(
          padding: const EdgeInsets.all(AppSpacing.d16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.phone,
                style: AppTextStyles.labelMedium.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.d8),
              if (number != null)
                SelectableText(number, style: AppTextStyles.titleLarge)
              else
                Text(
                  l10n.pharmacyNoPhoneHint,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: AppSpacing.d16),
              AppButton.filled(
                onPressed: number != null
                    ? () => callPharmacy(context, pharmacy.phone)
                    : null,
                isExpanded: true,
                leadingIcon: const Icon(Icons.call_rounded),
                child: Text(
                  number != null ? l10n.pharmacyCall : l10n.pharmacyNoPhone,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.d16),
        Text(
          l10n.pharmacyAtPharmacyNote,
          style: AppTextStyles.bodySmall.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  double? _distanceKm() {
    final from = origin;
    if (from == null) return null;
    if (!hasCoordinates(pharmacy.latitude, pharmacy.longitude)) return null;
    if (!hasCoordinates(from.latitude, from.longitude)) return null;
    return haversineKm(
      from.latitude,
      from.longitude,
      pharmacy.latitude!,
      pharmacy.longitude!,
    );
  }
}
