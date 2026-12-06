import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';
import 'package:delwaqty/features/customer/delivery/data/datasources/remote/delivery_trip_tracking_source.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/features/customer/ride/domain/entities/ride.dart';
import 'package:delwaqty/features/customer/ride/presentation/widgets/ride_map.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The live map is useful only while a driver is assigned and the trip is
/// not finished.
bool shouldShowLiveMap(RideStatus status, {required bool hasDriver}) =>
    hasDriver && !status.isTerminal;

/// Live map + driver card on the commerce order page. Resolves the delivery
/// ride linked to the order, then streams it (same source as the direct
/// delivery tracking page). Renders nothing until a driver is assigned.
class OrderLiveMapSection extends ConsumerWidget {
  const OrderLiveMapSection({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final linked = ref.watch(orderDeliveryRideProvider(orderId)).value;
    if (linked == null || linked.driverId == null) {
      return const SizedBox.shrink();
    }
    final ride = ref.watch(deliveryTripStreamProvider(linked.id)).value;
    // The two snapshots must AGREE on who the captain is. The trip poll
    // can still hold a previous assignment after the lookup already
    // reports a different driver (reassignment): showing that snapshot's
    // photo, name and call button would let the customer call the WRONG
    // person. When they disagree the card withholds the captain.
    final linkedDriverId = linked?.driverId;
    final tripDriverId = ride?.driverId;
    final hasDriver = linkedDriverId != null && linkedDriverId == tripDriverId;
    if (ride == null ||
        !shouldShowLiveMap(ride.status, hasDriver: hasDriver)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final driverPos =
        ride.driverLatitude != null && ride.driverLongitude != null
        ? LatLng(ride.driverLatitude!, ride.driverLongitude!)
        : null;
    final phone = ride.driverPhone;
    // The ride's real ETA; 30-40 is only the fallback when the ride
    // carries no estimate (null or zero).
    final etaMinutes = ride.estimatedMinutes;
    final etaLabel = etaMinutes != null && etaMinutes > 0
        ? l10n.estimatedDeliveryTime('$etaMinutes')
        : l10n.estimatedDeliveryTime('30-40');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.d16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusCard,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RideMap(
              pickup: LatLng(ride.pickupLatitude, ride.pickupLongitude),
              dropoff: LatLng(ride.dropoffLatitude, ride.dropoffLongitude),
              driver: driverPos,
              height: 280,
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.d16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: AppSpacing.d24,
                    backgroundColor: AppColors.brandLavender,
                    backgroundImage: ride.driverPhoto != null
                        ? NetworkImage(ride.driverPhoto!)
                        : null,
                    onBackgroundImageError: ride.driverPhoto != null
                        ? (_, _) {}
                        : null,
                    child: ride.driverPhoto == null
                        ? const Icon(
                            Icons.person_rounded,
                            color: AppColors.brandPurple,
                          )
                        : null,
                  ),
                  const SizedBox(width: AppSpacing.d12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ride.driverName?.isNotEmpty == true
                              ? isolateLtr(ride.driverName!)
                              : l10n.driver,
                          style: AppTextStyles.titleSmall.copyWith(
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.d4),
                        Text(
                          etaLabel,
                          style: AppTextStyles.bodySmall.copyWith(
                            // Theme-aware muted token: the fixed slate is
                            // ~3.5:1 on a dark card; onSurfaceVariant is
                            // ~10:1 dark / ~9:1 light.
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (phone != null && phone.isNotEmpty)
                    IconButton.filledTonal(
                      tooltip: l10n.callDriver,
                      icon: const Icon(Icons.phone_rounded),
                      onPressed: () async {
                        final uri = Uri.parse('tel:$phone');
                        if (await canLaunchUrl(uri)) await launchUrl(uri);
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
