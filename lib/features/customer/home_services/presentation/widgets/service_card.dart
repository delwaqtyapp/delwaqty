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
/// 68dp: 12 padding, a 44dp two-line block (name over address), 12 padding.
/// The 40dp icon sits inside that block, and the call button sits beside the
/// address rather than on its own row - which is what lets four fit on a
/// screen instead of three.
class ServiceCardMetrics {
  const ServiceCardMetrics._();

  static const double height = 68;
  static const double icon = 40;
  static const double block = 44;
  static const double padding = 12;
  static const double callButton = 44;
  static const double gapBetweenCards = 12;

  /// Two lines, decided 21 Dec: at 320dp the name has about 236dp once the
  /// pill leaves its line, which clears an ordinary Cairo workshop name by
  /// 6dp - too thin to rely on, so a long name wraps instead of ellipsizing.
  static const int nameLines = 2;

  /// Grows with the text scale so a large-text customer never gets a clipped
  /// address; the proportions above are the base.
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
      // A floor, not a height: the name may take two lines at 320dp (decided
      // 21 Dec - it costs no capability, where dropping the call icon would
      // lose one-tap call), and the card grows by the line rather than
      // clipping it. At 390dp the name fits on one line and the card is the
      // 68dp the four-per-screen budget was drawn around.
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
      child: Row(
        children: [
          _glyph(dark),
          const SizedBox(width: AppSpacing.d12),
          Expanded(child: _identity(dark)),
          if (entry.canCall) ...[
            const SizedBox(width: AppSpacing.d8),
            _callButton(context),
          ],
        ],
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
          _address(dark),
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

  Widget _address(bool dark) {
    final address = entry.address?.trim();
    return Row(
      children: [
        if (address != null && address.isNotEmpty) ...[
          Icon(
            Icons.place_outlined,
            size: AppSpacing.d16,
            color: HomeGlass.premiumCardMuted(dark),
          ),
          const SizedBox(width: AppSpacing.d4),
          Expanded(
            child: Text(
              address,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.labelXSmall.copyWith(
                color: HomeGlass.premiumCardMuted(dark),
              ),
            ),
          ),
        ] else
          const Spacer(),
        const SizedBox(width: AppSpacing.d8),
        // The pill used to share the name's line, which is what left the name
        // 97dp at 320dp. It sits here now, and the name has the row.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerEnd,
            child: _openPill(),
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
