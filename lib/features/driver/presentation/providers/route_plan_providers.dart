import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/features/driver/domain/route/stop_route_planner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The deliveries the captain is carrying right now, for the route screen.
///
/// Auto-disposed: the poll stops the moment the screen closes, so a captain
/// who parks the app on the hub is not charged for a route nobody is looking
/// at. Re-emits when a stop is completed or a new order is added.
final captainActiveDeliveriesProvider = StreamProvider.autoDispose
    .family<List<DeliveryOrder>, String>((ref, driverId) {
      return ref
          .watch(deliveryRepositoryProvider)
          .watchActiveDeliveries(driverId);
    });

/// The planner the route screen uses: one instance, one speed assumption.
final stopRoutePlannerProvider = Provider<StopRoutePlanner>(
  (ref) => const StopRoutePlanner(),
);
