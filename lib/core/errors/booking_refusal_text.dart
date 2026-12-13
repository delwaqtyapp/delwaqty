import 'package:delwaqty/core/errors/booking_refusal.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

String bookingRefusalText(
  Object error,
  AppLocalizations l10n, {
  required String fallback,
}) {
  if (error is! BookingRefusal) return fallback;
  return switch (error.code) {
    'PAST_SLOT' => l10n.bookingSlotPassed,
    'SLOT_TAKEN' => l10n.bookingSlotTaken,
    'PROVIDER_UNAVAILABLE' ||
    'PROVIDER_NOT_FOUND' => l10n.bookingProviderUnavailable,
    'RESERVATIONS_DISABLED' ||
    'MERCHANT_NOT_FOUND' => l10n.reservationsUnavailable,
    _ => fallback,
  };
}
