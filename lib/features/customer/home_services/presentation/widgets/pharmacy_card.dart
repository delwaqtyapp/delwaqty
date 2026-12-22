import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/geo_location.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/services/maps/maps_service.dart';
import 'package:delwaqty/shared/widgets/pressable_scale.dart';

/// The pharmacy card's measurements (revised design, 2026-12-21).
///
/// Stacked, every line full width, because at 320dp there is 296dp of card and
/// two columns cannot both carry real content in that: the old 120dp map box
/// left the identity column 102dp wide and the address ellipsized.
///
/// 12 padding, the name (one line), 4, the address (up to two lines), 12, the
/// actions row (pill and directions, 32dp), 12, the 48dp call button, 8, the
/// note, 12. Nothing here is pinned to a total height: the card grows with the
/// text scale rather than clipping, which is the 320dp case rather than a
/// reason to pin a bigger number.
class PharmacyCardMetrics {
  const PharmacyCardMetrics._();

  static const double padding = 12;
  static const double gapAfterName = 4;
  static const double gapBeforeActions = 12;
  static const double actions = 32;
  static const double gapBeforeCall = 12;
  static const double call = 48;
  static const double gapBeforeNote = 8;
  static const double note = 20;

  /// Two lines is what the longest realistic Cairo address needs at 276dp of
  /// text width, and it gets them: the address is the reason this card exists.
  static const int addressLines = 2;
}

/// The pharmacy row of the Services directory, as revised on 2026-12-21.
///
/// A pharmacy is not a shop type (founder's ruling, 19 Dec), so this card is
/// how a customer finds one: the name, the address, whether it is open, the
/// way there, and the number to call for prices and a delivery request.
///
/// The map thumbnail is gone. His brief asked for "an address, a map pin and a
/// phone number", and the 120dp thumbnail was what took the address's width -
/// a pin is what he asked for, the Directions button opens the real map, and a
/// thumbnail cannot be navigated from on a weak phone anyway. The number is on
/// the call button rather than in a separate line, so it is readable and the
/// button stays the large tap target a weak phone needs.
class PharmacyCard extends ConsumerWidget {
  const PharmacyCard({
    super.key,
    required this.entry,
    required this.openLabel,
    required this.closedLabel,
    required this.directionsLabel,
    required this.callLabel,
    required this.callWithNumber,
    required this.noteLabel,
    this.onTap,
  });

  final ServiceDirectoryEntry entry;
  final String openLabel;
  final String closedLabel;
  final String directionsLabel;

  /// The call button's label when there is no number to show.
  final String callLabel;

  /// The call button's label with the number on it: "Call · 01001234567".
  /// Built from the l10n key rather than concatenated here, so the separator
  /// and the number's place in the sentence belong to the copy.
  final String Function(String number) callWithNumber;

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
          _name(dark),
          if (_addressText != null) ...[
            const SizedBox(height: PharmacyCardMetrics.gapAfterName),
            _address(dark),
          ],
          const SizedBox(height: PharmacyCardMetrics.gapBeforeActions),
          _actions(context, ref, dark),
          const SizedBox(height: PharmacyCardMetrics.gapBeforeCall),
          _callButton(context),
          const SizedBox(height: PharmacyCardMetrics.gapBeforeNote),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: PharmacyCardMetrics.note,
            ),
            child: Text(
              noteLabel,
              textAlign: TextAlign.start,
              style: AppTextStyles.labelXSmall.copyWith(
                color: HomeGlass.premiumCardMuted(dark),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return content;
    return PressableScale(onTap: onTap!, child: content);
  }

  String? get _addressText {
    final address = entry.address?.trim();
    return address == null || address.isEmpty ? null : address;
  }

  Widget _name(bool dark) {
    return Text(
      entry.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.titleMedium.copyWith(
        color: HomeGlass.premiumCardText(dark),
        fontWeight: FontWeight.w800,
      ),
    );
  }

  Widget _address(bool dark) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            Icons.place_outlined,
            size: AppSpacing.d16,
            color: HomeGlass.premiumCardMuted(dark),
          ),
        ),
        const SizedBox(width: AppSpacing.d4),
        Expanded(
          child: Text(
            _addressText!,
            maxLines: PharmacyCardMetrics.addressLines,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.bodySmall.copyWith(
              color: HomeGlass.premiumCardMuted(dark),
            ),
          ),
        ),
      ],
    );
  }

  /// The pill and Directions share one row: the pill is off the name's line,
  /// which is what had been squeezing the identity column, and Directions
  /// sits at the far end where the thumb reaches it.
  Widget _actions(BuildContext context, WidgetRef ref, bool dark) {
    return SizedBox(
      height: PharmacyCardMetrics.actions,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Both ends scale down rather than overflow at a large text scale:
          // the pill and the directions label are what grow together on a
          // 296dp card.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: _openPill(dark),
            ),
          ),
          const SizedBox(width: AppSpacing.d8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: _directions(context, ref),
            ),
          ),
        ],
      ),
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

  Widget _directions(BuildContext context, WidgetRef ref) {
    return TextButton.icon(
      onPressed: entry.hasLocation ? () => _openDirections(ref) : null,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.brandPurple,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d8),
        minimumSize: const Size(0, PharmacyCardMetrics.actions),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      icon: const Icon(Icons.navigation_outlined, size: AppSpacing.d16),
      label: Text(
        directionsLabel,
        style: AppTextStyles.labelSmall.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }

  void _openDirections(WidgetRef ref) {
    final lat = entry.latitude;
    final lon = entry.longitude;
    if (lat == null || lon == null) return;
    ref
        .read(mapsServiceProvider)
        .openNavigation(GeoLocation(latitude: lat, longitude: lon));
  }

  Widget _callButton(BuildContext context) {
    final phone = entry.phone?.trim();
    final hasNumber = entry.canCall && phone != null;
    return SizedBox(
      height: PharmacyCardMetrics.call,
      child: FilledButton.icon(
        onPressed: hasNumber ? () => _call(context) : null,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.brandPurple,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.d12),
          ),
        ),
        icon: const Icon(Icons.call_outlined, size: AppSpacing.d20),
        label: Text(
          hasNumber ? callWithNumber(phone) : callLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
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
      messenger.showTrackedSnackBar(SnackBar(content: Text(phone)));
    }
  }
}
