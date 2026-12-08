import 'package:flutter/widgets.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// "850 م" under a kilometre, "4.2 كم" beyond, using the platform's existing
/// distance wording so a pharmacy reads like every other place in the app.
String? pharmacyDistanceText(BuildContext context, double? km) {
  if (km == null) return null;
  final l10n = AppLocalizations.of(context);
  final formatted = formatDistance(km);
  return formatted.meters
      ? l10n.homeDistanceMeters(formatted.value)
      : l10n.homeDistanceKm(formatted.value);
}
