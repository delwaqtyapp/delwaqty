import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/pharmacy_distance_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_button.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';

/// One pharmacy in the directory: who it is, how far it is, and the one
/// action the card exists for - calling the counter.
///
/// The card paints nothing itself; the surface, radius and shadow come from
/// [PremiumCard] so the pharmacy list follows the design system's tokens
/// wherever they land next.
class PharmacyCard extends StatelessWidget {
  const PharmacyCard({
    required this.pharmacy,
    required this.onCall,
    super.key,
    this.distanceKm,
    this.onOpen,
  });

  final Pharmacy pharmacy;
  final VoidCallback onCall;
  final double? distanceKm;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final number = pharmacy.dialNumber;
    final distance = pharmacyDistanceText(context, distanceKm);
    final address = pharmacy.address;

    return PremiumCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(AppSpacing.d16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: AppSpacing.d20,
                backgroundColor: colors.primaryContainer,
                child: Icon(
                  Icons.local_pharmacy_rounded,
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: AppSpacing.d12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pharmacy.name,
                      style: AppTextStyles.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (address != null && address.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.d4),
                      Text(
                        address,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.d8),
                    Wrap(
                      spacing: AppSpacing.d12,
                      runSpacing: AppSpacing.d4,
                      children: [
                        _MetaRow(
                          icon: pharmacy.isOpen
                              ? Icons.lock_open_rounded
                              : Icons.lock_outline_rounded,
                          label: pharmacy.isOpen ? l10n.openNow : l10n.closed,
                        ),
                        if (distance != null)
                          _MetaRow(
                            icon: Icons.near_me_outlined,
                            label: distance,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.d12),
          Row(
            children: [
              Icon(
                Icons.call_outlined,
                size: AppSpacing.d16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.d8),
              Expanded(
                child: Text(
                  number ?? l10n.pharmacyNoPhoneHint,
                  style: number != null
                      ? AppTextStyles.titleSmall
                      : AppTextStyles.bodySmall.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.d12),
          // The primary action of the card. Disabled - not hidden - when the
          // pharmacy has no usable number, so the customer can see why there
          // is nothing to press.
          AppButton.filled(
            onPressed: number != null ? onCall : null,
            isExpanded: true,
            leadingIcon: const Icon(Icons.call_rounded),
            child: Text(
              number != null ? l10n.pharmacyCall : l10n.pharmacyNoPhone,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: colors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.d4),
        Text(
          label,
          style: AppTextStyles.labelMedium.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
