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
/// orders that are still moving, and nothing else. These pin the rule and the
/// provider that applies it, including the case that matters most - a
/// delivered order must stop counting, or the dot never clears.
void main() {
  group('isLiveOrder', () {
    test('every moving status is live', () {
      for (final status in [
        OrderStatus.pending,
        OrderStatus.confirmed,
        OrderStatus.preparing,
        OrderStatus.ready,
        OrderStatus.pickedUp,
        OrderStatus.inTransit,
      ]) {
        expect(isLiveOrder(_order(status)), isTrue, reason: '$status is live');
      }
    });

    test('a delivered or cancelled order is not live', () {
      expect(isLiveOrder(_order(OrderStatus.delivered)), isFalse);
      expect(isLiveOrder(_order(OrderStatus.cancelled)), isFalse);
    });
  });

  group('activeOrdersProvider', () {
    test('keeps only the moving orders', () async {
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(_SignedIn.new),
          orderRepositoryProvider.overrideWithValue(
            _OrdersRepository([
              _order(OrderStatus.delivered),
              _order(OrderStatus.preparing),
              _order(OrderStatus.cancelled),
              _order(OrderStatus.inTransit),
            ]),
          ),
        ],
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
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(_SignedIn.new),
          orderRepositoryProvider.overrideWithValue(
            _OrdersRepository([_order(OrderStatus.delivered)]),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(activeOrdersProvider.future);
      expect(container.read(hasActiveOrderProvider), isFalse);
    });

    test('a signed-out customer is not queried and has no dot', () async {
      final repo = _OrdersRepository([_order(OrderStatus.preparing)]);
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(_SignedOut.new),
          orderRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(activeOrdersProvider.future), isEmpty);
      expect(repo.calls, 0, reason: 'no session, no query, no dot');
      expect(container.read(hasActiveOrderProvider), isFalse);
    });
  });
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

class _OrdersRepository implements OrderRepository {
  _OrdersRepository(this.orders);
  final List<Order> orders;
  int calls = 0;

  @override
  Future<List<Order>> getOrders({
    OrderStatus? status,
    int limit = 20,
    int offset = 0,
  }) async {
    calls++;
    return orders;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
