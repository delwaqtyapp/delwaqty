import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/radar/data/radar_api.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Color radarLevelColor(BuildContext context, RadarLevel level) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (level) {
    RadarLevel.green => dark ? AppColors.successDark : AppColors.successLight,
    RadarLevel.amber => dark ? AppColors.warningDark : AppColors.warningLight,
    RadarLevel.red => dark ? AppColors.errorDark : AppColors.errorLight,
  };
}

/// Color is never the only signal: every level also has an icon and a label.
IconData radarLevelIcon(RadarLevel level) => switch (level) {
  RadarLevel.green => Icons.check_circle_rounded,
  RadarLevel.amber => Icons.warning_amber_rounded,
  RadarLevel.red => Icons.error_rounded,
};

String radarLevelLabel(AppLocalizations l10n, RadarLevel level) =>
    switch (level) {
      RadarLevel.green => l10n.problemRadarLevelGreen,
      RadarLevel.amber => l10n.problemRadarLevelAmber,
      RadarLevel.red => l10n.problemRadarLevelRed,
    };

String radarClassLabel(AppLocalizations l10n, RadarClass c) => switch (c) {
  RadarClass.code => l10n.problemRadarClassCode,
  RadarClass.ops => l10n.problemRadarClassOps,
  RadarClass.ux => l10n.problemRadarClassUx,
};

/// The display name of a signal. An unknown key (a signal added later on the
/// server) falls back to the key itself.
String radarSignalName(AppLocalizations l10n, String key) => switch (key) {
  'order_pending_unconfirmed' => l10n.problemRadarSignalOrderPendingUnconfirmed,
  'order_ready_no_driver' => l10n.problemRadarSignalOrderReadyNoDriver,
  'order_dispatch_failed' => l10n.problemRadarSignalOrderDispatchFailed,
  'order_prep_late' => l10n.problemRadarSignalOrderPrepLate,
  'order_delivery_late' => l10n.problemRadarSignalOrderDeliveryLate,
  'merchant_unanswered' => l10n.problemRadarSignalMerchantUnanswered,
  'cash_not_collected' => l10n.problemRadarSignalCashNotCollected,
  'topup_pending_long' => l10n.problemRadarSignalTopupPendingLong,
  'driver_delays' => l10n.problemRadarSignalDriverDelays,
  'push_failed' => l10n.problemRadarSignalPushFailed,
  'payment_failed' => l10n.problemRadarSignalPaymentFailed,
  'otp_lockouts' => l10n.problemRadarSignalOtpLockouts,
  'otp_expired_unverified' => l10n.problemRadarSignalOtpExpiredUnverified,
  _ => key,
};

/// A known order, request or push status in the user's language. An unknown
/// value falls back to the raw text.
String radarStatusLabel(AppLocalizations l10n, String s) => switch (s) {
  'pending' => l10n.problemRadarStatusPending,
  'confirmed' => l10n.problemRadarStatusConfirmed,
  'preparing' => l10n.problemRadarStatusPreparing,
  'ready' => l10n.problemRadarStatusReady,
  'delivering' => l10n.problemRadarStatusDelivering,
  'delivered' => l10n.problemRadarStatusDelivered,
  'failed' => l10n.problemRadarStatusFailed,
  'sent' => l10n.problemRadarStatusSent,
  'locked' => l10n.problemRadarStatusLocked,
  'expired' => l10n.problemRadarStatusExpired,
  'within_allowance' => l10n.problemRadarStatusWithinAllowance,
  'over_allowance' => l10n.problemRadarStatusOverAllowance,
  _ => s,
};

/// The place of a signal in the user's language, or null when the server text
/// is not one we have a translation for (the card then hides the line).
String? radarWhereLabel(AppLocalizations l10n, String where) => switch (where) {
  'orders / merchant confirm' => l10n.problemRadarWhereMerchantConfirm,
  'dispatch / order_dispatch' => l10n.problemRadarWhereDispatch,
  'dispatch / redispatch' => l10n.problemRadarWhereRedispatch,
  'orders / preparing' => l10n.problemRadarWherePreparing,
  'delivery / in transit' => l10n.problemRadarWhereInTransit,
  'delivery / cash collection' => l10n.problemRadarWhereCashCollection,
  'wallet / topup review' => l10n.problemRadarWhereTopupReview,
  'delivery / driver delay' => l10n.problemRadarWhereDriverDelay,
  'notifications / push' => l10n.problemRadarWherePush,
  'checkout / payment' => l10n.problemRadarWherePayment,
  'login / verify_otp' => l10n.problemRadarWhereVerifyOtp,
  'login / otp_sent' => l10n.problemRadarWhereOtpSent,
  _ => null,
};

/// Under 60 minutes: minutes. Under 48 hours: hours. Otherwise days.
String radarAgeLabel(AppLocalizations l10n, int minutes) {
  if (minutes < 60)
    return l10n.problemRadarAgeMinutes(minutes < 0 ? 0 : minutes);
  final hours = minutes ~/ 60;
  if (hours < 48) return l10n.problemRadarAgeHours(hours);
  return l10n.problemRadarAgeDays(hours ~/ 24);
}

/// A small label chip: icon plus text on a tinted pill.
class RadarPill extends StatelessWidget {
  const RadarPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppSpacing.borderRadiusFull,
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
