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

/// True when [order] is one the customer should still be told about.
bool isLiveOrder(Order order) => liveOrderStatuses.contains(order.status);

/// The customer's own orders that are still moving, newest first.
///
/// This is the source the bottom bar's orders dot would read. It is a read of
/// the same list the orders page shows (`orderRepository.getOrders`), bounded
/// by the customer-path read timeout so a stalled connection ends in a state
/// the caller can act on rather than in a spinner.
///
/// An empty list is the right answer for a signed-out customer: no orders, no
/// dot, and no query.
final activeOrdersProvider = FutureProvider<List<Order>>((ref) async {
  final auth = ref.watch(authStateProvider);
  if (auth is! AuthAuthenticated) return const <Order>[];

  final orders = await ref
      .watch(orderRepositoryProvider)
      .getOrders(limit: 20)
      .withCustomerReadTimeout();

  return orders.where(isLiveOrder).toList(growable: false);
});

/// Whether the orders destination should carry its dot.
///
/// Loading and error both read as "no dot": the dot is a nudge, and a nudge
/// that appears because a request failed would be a lie the customer cannot
/// clear.
final hasActiveOrderProvider = Provider<bool>((ref) {
  return ref
      .watch(activeOrdersProvider)
      .maybeWhen(data: (orders) => orders.isNotEmpty, orElse: () => false);
});
