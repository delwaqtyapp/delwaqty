import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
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
    if (ride == null ||
        !shouldShowLiveMap(ride.status, hasDriver: ride.driverId != null)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final driverPos =
        ride.driverLatitude != null && ride.driverLongitude != null
        ? LatLng(ride.driverLatitude!, ride.driverLongitude!)
        : null;
    final phone = ride.driverPhone;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RideMap(
              pickup: LatLng(ride.pickupLatitude, ride.pickupLongitude),
              dropoff: LatLng(ride.dropoffLatitude, ride.dropoffLongitude),
              driver: driverPos,
              height: 220,
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.delivery_dining_rounded),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ride.driverName?.isNotEmpty == true
                              ? isolateLtr(ride.driverName!)
                              : l10n.driver,
                          style: theme.textTheme.titleSmall,
                        ),
                        if (ride.estimatedMinutes != null)
                          Text(
                            l10n.estimatedDeliveryTime(ride.estimatedMinutes!),
                            style: theme.textTheme.bodySmall,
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
