import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/net/read_timeout.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';

/// The statuses in which an order is still moving: the customer has something
/// to watch, or something to collect. Delivered and cancelled are over, and
/// `pending` counts because the shop has not answered yet.
const Set<OrderStatus> liveOrderStatuses = {
  OrderStatus.pending,
  OrderStatus.confirmed,
  OrderStatus.preparing,
  OrderStatus.ready,
  OrderStatus.pickedUp,
  OrderStatus.inTransit,
};

/// The customer's own orders that are still moving, newest first.
///
/// This is the source the bottom bar's orders dot would read. It is a read of
/// the same list the orders page shows (`orderRepository.getOrders`), bounded
/// by the customer-path read timeout so a stalled connection ends in a state
/// the caller can act on rather than in a spinner.
///
/// [liveOrderStatuses] goes to the server as the query's own filter, not to a
/// filter over the rows on the way back. The difference is the case the dot
/// exists for: a pending order from last week sitting behind twenty delivered
/// ones is invisible in the newest twenty of every status, and visible in the
/// newest twenty of the moving ones.
///
/// An empty list is the right answer for a signed-out customer: no orders, no
/// dot, and no query.
final activeOrdersProvider = FutureProvider<List<Order>>((ref) async {
  final auth = ref.watch(authStateProvider);
  if (auth is! AuthAuthenticated) return const <Order>[];

  return ref
      .watch(orderRepositoryProvider)
      .getOrders(statuses: liveOrderStatuses, limit: 20)
      .withCustomerReadTimeout();
});

/// Whether the orders destination should carry its dot.
///
/// Loading and error both read as "no dot": the dot is a nudge, and a nudge
/// that appears because a request failed would be a lie the customer cannot
/// clear. Riverpod retries the failed read on its own, so the dot comes back
/// when the connection does.
final hasActiveOrderProvider = Provider<bool>((ref) {
  return ref
      .watch(activeOrdersProvider)
      .maybeWhen(data: (orders) => orders.isNotEmpty, orElse: () => false);
});
