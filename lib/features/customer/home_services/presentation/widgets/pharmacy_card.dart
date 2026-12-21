import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/geo_location.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/services/maps/maps_service.dart';
import 'package:delwaqty/shared/widgets/pressable_scale.dart';

/// The pharmacy card's measurements (design lane, 2026-12-19).
///
/// 208dp when the text block fits: 12 padding, a 96dp row (map beside the name,
/// the open pill and the address), 12, the 48dp call button, 8, the 20dp note,
/// 12. The row is `max(96, text block)`: at a large text scale the text grows
/// past 96 and the card grows with it rather than clipping - the 320dp case,
/// not a reason to pin a bigger number. Every part is named here so the card
/// stays a one-line change.
class PharmacyCardMetrics {
  const PharmacyCardMetrics._();

  static const double padding = 12;
  static const double row = 96;
  static const double mapWidth = 120;
  static const double gap = 12;
  static const double call = 48;
  static const double gapBeforeNote = 8;
  static const double note = 20;
}

/// The pharmacy row of the Services directory, as approved on 2026-12-19.
///
/// It is the only card that carries a map. Everything else in the directory
/// gets a pin beside its address - the founder's own rule, because a weak
/// phone should not draw a map per row. The card shows where the pharmacy is,
/// how to get there, and how to call it; the last line says the rest happens
/// on the phone, because prices and ordering are the pharmacy's, not ours.
class PharmacyCard extends ConsumerWidget {
  const PharmacyCard({
    super.key,
    required this.entry,
    required this.openLabel,
    required this.closedLabel,
    required this.directionsLabel,
    required this.callLabel,
    required this.noteLabel,
    this.onTap,
  });

  final ServiceDirectoryEntry entry;
  final String openLabel;
  final String closedLabel;
  final String directionsLabel;
  final String callLabel;

  /// The line under the call button: prices and ordering are with the
  /// pharmacy, by phone.
  final String noteLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final content = Container(
      decoration: BoxDecoration(
        color: HomeGlass.premiumCardSurface(dark),
        borderRadius: AppSpacing.borderRadiusXxl,
        border: Border.all(color: HomeGlass.premiumCardBorder(dark)),
        boxShadow: [
          BoxShadow(
            color: AppColors.brandPurple.withValues(alpha: dark ? 0.28 : 0.12),
            blurRadius: 22,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      padding: const EdgeInsets.all(PharmacyCardMetrics.padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: PharmacyCardMetrics.row,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _map(context, ref, dark),
                const SizedBox(width: PharmacyCardMetrics.gap),
                Expanded(child: _identity(context, dark)),
              ],
            ),
          ),
          const SizedBox(height: PharmacyCardMetrics.gap),
          _callButton(context),
          const SizedBox(height: PharmacyCardMetrics.gapBeforeNote),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: PharmacyCardMetrics.note,
            ),
            child: Center(
              child: Text(
                noteLabel,
                textAlign: TextAlign.center,
                style: AppTextStyles.labelXSmall.copyWith(
                  color: HomeGlass.premiumCardMuted(dark),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return content;
    return PressableScale(onTap: onTap!, child: content);
  }

  Widget _identity(BuildContext context, bool dark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                entry.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.titleMedium.copyWith(
                  color: HomeGlass.premiumCardText(dark),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.d8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: _openPill(dark),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.d4),
        if (entry.address != null && entry.address!.trim().isNotEmpty)
          Row(
            children: [
              Icon(
                Icons.place_outlined,
                size: AppSpacing.d16,
                color: HomeGlass.premiumCardMuted(dark),
              ),
              const SizedBox(width: AppSpacing.d4),
              Expanded(
                child: Text(
                  entry.address!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: HomeGlass.premiumCardMuted(dark),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _openPill(bool dark) {
    final color = entry.isOpen ? AppColors.successLight : AppColors.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.d8,
        vertical: AppSpacing.d4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppSpacing.d24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: AppSpacing.d8,
            height: AppSpacing.d8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.d4),
          Text(
            entry.isOpen ? openLabel : closedLabel,
            style: AppTextStyles.labelXSmall.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _map(BuildContext context, WidgetRef ref, bool dark) {
    if (!entry.hasLocation) {
      return Container(
        width: PharmacyCardMetrics.mapWidth,
        height: PharmacyCardMetrics.row,
        decoration: BoxDecoration(
          color: HomeGlass.premiumCardBorder(dark),
          borderRadius: BorderRadius.circular(AppSpacing.d12),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.place_outlined,
          color: HomeGlass.premiumCardMuted(dark),
        ),
      );
    }
    final centre = GeoLocation(
      latitude: entry.latitude!,
      longitude: entry.longitude!,
    );
    final url = ref
        .read(mapsServiceProvider)
        .getStaticMapImage(centre, 15, '240x192');
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.d12),
      child: SizedBox(
        width: PharmacyCardMetrics.mapWidth,
        height: PharmacyCardMetrics.row,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  Container(color: HomeGlass.premiumCardBorder(dark)),
            ),
            Align(
              alignment: AlignmentDirectional.bottomStart,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.d8),
                child: _directionsChip(ref, centre),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _directionsChip(WidgetRef ref, GeoLocation centre) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppSpacing.d24),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.d24),
        onTap: () => ref.read(mapsServiceProvider).openNavigation(centre),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.d8,
            vertical: AppSpacing.d4,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.navigation_outlined,
                size: AppSpacing.d16,
                color: AppColors.brandPurple,
              ),
              const SizedBox(width: AppSpacing.d4),
              Text(
                directionsLabel,
                style: AppTextStyles.labelXSmall.copyWith(
                  color: AppColors.brandPurple,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _callButton(BuildContext context) {
    return SizedBox(
      height: PharmacyCardMetrics.call,
      child: FilledButton.icon(
        onPressed: entry.canCall ? () => _call(context) : null,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.brandPurple,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.d12),
          ),
        ),
        icon: const Icon(Icons.call_outlined, size: AppSpacing.d20),
        label: Text(
          callLabel,
          style: AppTextStyles.labelLarge.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Future<void> _call(BuildContext context) async {
    final phone = entry.phone?.trim();
    if (phone == null || phone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: phone);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(phone)));
    }
  }
}
