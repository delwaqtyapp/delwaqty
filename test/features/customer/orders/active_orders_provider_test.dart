import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/orders/presentation/providers/active_orders_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The orders dot needs a source that means something: the customer's own
/// orders that are still moving, and nothing else. These pin the rule, the
/// statuses the provider asks the server for, and the three ways it shows no
/// dot - nothing moving, a failed read, and no session at all.
void main() {
  group('liveOrderStatuses', () {
    test('counts every status in which the order is still moving', () {
      expect(liveOrderStatuses, {
        OrderStatus.pending,
        OrderStatus.confirmed,
        OrderStatus.preparing,
        OrderStatus.ready,
        OrderStatus.pickedUp,
        OrderStatus.inTransit,
      });
    });

    test('a delivered or cancelled order is over', () {
      expect(liveOrderStatuses, isNot(contains(OrderStatus.delivered)));
      expect(liveOrderStatuses, isNot(contains(OrderStatus.cancelled)));
    });
  });

  group('activeOrdersProvider', () {
    test('asks the server for only the moving statuses', () async {
      final repo = _OrdersRepository(const []);
      final container = _container(repo);
      addTearDown(container.dispose);

      await container.read(activeOrdersProvider.future);

      expect(
        repo.statusesAsked,
        liveOrderStatuses,
        reason: 'the filter belongs in the query, not over the rows it returns',
      );
    });

    test('a moving order older than the newest twenty still counts', () async {
      // What the query returns is what the dot sees: the repository applies the
      // statuses it was given, so a week of delivered orders cannot push a
      // stuck pending one out of the list.
      final repo = _OrdersRepository([
        for (var i = 0; i < 20; i++) _order(OrderStatus.delivered),
        _order(OrderStatus.pending),
      ]);
      final container = _container(repo);
      addTearDown(container.dispose);

      final active = await container.read(activeOrdersProvider.future);

      expect(active.map((o) => o.status), [OrderStatus.pending]);
      expect(container.read(hasActiveOrderProvider), isTrue);
    });

    test('keeps the moving orders and nothing else', () async {
      final container = _container(
        _OrdersRepository([
          _order(OrderStatus.delivered),
          _order(OrderStatus.preparing),
          _order(OrderStatus.cancelled),
          _order(OrderStatus.inTransit),
        ]),
      );
      addTearDown(container.dispose);

      final active = await container.read(activeOrdersProvider.future);
      expect(active.map((o) => o.status), [
        OrderStatus.preparing,
        OrderStatus.inTransit,
      ]);
      expect(container.read(hasActiveOrderProvider), isTrue);
    });

    test('a customer with nothing moving has no dot', () async {
      final container = _container(
        _OrdersRepository([_order(OrderStatus.delivered)]),
      );
      addTearDown(container.dispose);

      await container.read(activeOrdersProvider.future);
      expect(container.read(hasActiveOrderProvider), isFalse);
    });

    test('a failed read shows no dot', () async {
      final repo = _OrdersRepository(const [], fail: true);
      // Riverpod retries a failed provider with a backoff, so the error state
      // is only observable once retries are off. In the app the retry is the
      // behaviour we want: the dot comes back by itself when the connection
      // does, and until then there is no dot.
      final container = _container(repo, retry: false);
      addTearDown(container.dispose);

      Object? error;
      try {
        await container.read(activeOrdersProvider.future);
      } catch (e) {
        error = e;
      }
      expect(error, isA<Exception>());

      // Loading and error both read as no dot. Only loading was pinned before,
      // so a throwing repository could have grown an error card on the bar:
      // the dot is a nudge, and a nudge the customer cannot clear is worse
      // than none.
      expect(container.read(hasActiveOrderProvider), isFalse);
    });

    test('a signed-out customer is not queried and has no dot', () async {
      final repo = _OrdersRepository([_order(OrderStatus.preparing)]);
      final container = _container(repo, signedIn: false);
      addTearDown(container.dispose);

      expect(await container.read(activeOrdersProvider.future), isEmpty);
      expect(repo.calls, 0, reason: 'no session, no query, no dot');
      expect(container.read(hasActiveOrderProvider), isFalse);
    });
  });
}

ProviderContainer _container(
  _OrdersRepository repo, {
  bool signedIn = true,
  bool retry = true,
}) {
  return ProviderContainer(
    retry: retry ? null : (count, error) => null,
    overrides: [
      authStateProvider.overrideWith(signedIn ? _SignedIn.new : _SignedOut.new),
      orderRepositoryProvider.overrideWithValue(repo),
    ],
  );
}

Order _order(OrderStatus status) => Order(
  id: 'o-${status.name}',
  merchantId: 'm1',
  merchantName: 'Store',
  subtotal: 100,
  total: 100,
  status: status,
  createdAt: DateTime.utc(2026, 12, 19),
);

class _SignedIn extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: 'u1',
      email: 'test@example.com',
      fullName: 'Test',
      createdAt: DateTime.utc(2026, 1, 1),
    ),
  );
}

class _SignedOut extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

/// Stands in for the server: it applies the statuses it is given to the rows
/// it holds, so a provider that filtered in memory instead of asking would be
/// handed the delivered orders too and fail the assertions above.
class _OrdersRepository implements OrderRepository {
  _OrdersRepository(this.orders, {this.fail = false});

  final List<Order> orders;
  final bool fail;
  int calls = 0;
  Set<OrderStatus>? statusesAsked;

  @override
  Future<List<Order>> getOrders({
    Set<OrderStatus>? statuses,
    int limit = 20,
    int offset = 0,
  }) async {
    calls++;
    statusesAsked = statuses;
    if (fail) throw Exception('orders read failed');
    if (statuses == null || statuses.isEmpty)
      return orders.take(limit).toList();
    return orders
        .where((o) => statuses.contains(o.status))
        .take(limit)
        .toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
