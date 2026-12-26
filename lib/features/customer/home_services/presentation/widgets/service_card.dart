import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/shared/widgets/pressable_scale.dart';

/// The one place the ordinary card's measurements live (2026-12-19).
///
/// 68dp is a minimum for the compact row. The address and open pill have their
/// own lines, and the card grows when those lines or large text need more room.
/// At narrow widths, the call button also moves below the identity so it cannot
/// squeeze the name or address.
class ServiceCardMetrics {
  const ServiceCardMetrics._();

  static const double height = 68;
  static const double icon = 40;
  static const double block = 44;
  static const double padding = 12;
  static const double callButton = 44;
  static const double gapBetweenCards = 12;

  /// Below this inner width, the call button takes its own row so the name and
  /// address keep enough width to use their wrapped lines.
  static const double inlineCallMinWidth = 312;
  static const int addressLines = 3;

  /// The name can wrap to two lines before it is ellipsized.
  static const int nameLines = 2;

  /// The minimum height grows with text scale; wrapped content can grow further.
  static double heightFor(BuildContext context) =>
      height *
      MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5).toDouble();
}

/// A service provider row: a pin beside the address, never a map. Only the
/// pharmacy card carries one, so a weak phone draws one map per screen
/// instead of one per row.
class ServiceCard extends StatelessWidget {
  const ServiceCard({
    super.key,
    required this.entry,
    required this.openLabel,
    required this.closedLabel,
    required this.callLabel,
    this.onTap,
  });

  final ServiceDirectoryEntry entry;
  final String openLabel;
  final String closedLabel;
  final String callLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final content = Container(
      // A floor, not a height. The name and address use their own wrapped
      // lines; at narrow widths the call button also moves below them. The
      // card grows with its content and text scale instead of clipping lines.
      constraints: BoxConstraints(
        minHeight: ServiceCardMetrics.heightFor(context),
      ),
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
      padding: const EdgeInsets.symmetric(
        horizontal: ServiceCardMetrics.padding,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final callBelow =
              entry.canCall &&
              constraints.maxWidth < ServiceCardMetrics.inlineCallMinWidth;
          final mainRow = Row(
            children: [
              _glyph(dark),
              const SizedBox(width: AppSpacing.d12),
              Expanded(child: _identity(dark)),
              if (entry.canCall && !callBelow) ...[
                const SizedBox(width: AppSpacing.d8),
                _callButton(context),
              ],
            ],
          );
          if (!callBelow) return mainRow;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              mainRow,
              const SizedBox(height: AppSpacing.d4),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: _callButton(context),
              ),
            ],
          );
        },
      ),
    );

    if (onTap == null) return content;
    return PressableScale(onTap: onTap!, child: content);
  }

  Widget _glyph(bool dark) {
    final type = entry.categoryType;
    return Container(
      width: ServiceCardMetrics.icon,
      height: ServiceCardMetrics.icon,
      decoration: BoxDecoration(
        color: AppColors.brandLavenderSoft,
        borderRadius: BorderRadius.circular(AppSpacing.d12),
        border: Border.all(color: HomeGlass.premiumCardBorder(dark)),
      ),
      child: Icon(
        type == null ? Icons.handyman_outlined : serviceCategoryIcon(type),
        size: AppSpacing.d20,
        color: AppColors.brandPurple,
      ),
    );
  }

  Widget _identity(bool dark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.d4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.name,
            maxLines: ServiceCardMetrics.nameLines,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.titleSmall.copyWith(
              color: HomeGlass.premiumCardText(dark),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.d4),
          if (_addressText != null) _address(dark),
          const SizedBox(height: AppSpacing.d4),
          // The pill sits at the START of its own row, under the address, so
          // the open state lines up with the name and address it belongs to -
          // and with the pharmacy card, whose actions row also starts with it.
          // This is a choice, not an inherited default (2026-12-23): a66f3a5c4
          // moved the pill onto its own row to give the name its width, and the
          // end-alignment that came with it was never argued for - the layout
          // test asserts the pill's line, never its side.
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _openPill(),
          ),
        ],
      ),
    );
  }

  Widget _openPill() {
    final color = entry.isOpen ? AppColors.successLight : AppColors.textMuted;
    return Row(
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
    );
  }

  String? get _addressText {
    final address = entry.address?.trim();
    return address == null || address.isEmpty ? null : address;
  }

  Widget _address(bool dark) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.place_outlined,
          size: AppSpacing.d16,
          color: HomeGlass.premiumCardMuted(dark),
        ),
        const SizedBox(width: AppSpacing.d4),
        Expanded(
          child: Text(
            _addressText!,
            maxLines: ServiceCardMetrics.addressLines,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.labelXSmall.copyWith(
              color: HomeGlass.premiumCardMuted(dark),
            ),
          ),
        ),
      ],
    );
  }

  Widget _callButton(BuildContext context) {
    return SizedBox(
      height: ServiceCardMetrics.callButton,
      child: FilledButton.icon(
        onPressed: () => _call(context),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.brandPurple,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.d12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.d12),
          ),
        ),
        icon: const Icon(Icons.call_outlined, size: AppSpacing.d16),
        label: Text(
          callLabel,
          style: AppTextStyles.labelMedium.copyWith(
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
    final messenger = ScaffoldMessenger.of(context);
    try {
      await launchUrl(
        Uri(scheme: 'tel', path: phone),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      messenger.showTrackedSnackBar(SnackBar(content: Text(phone)));
    }
  }
}
