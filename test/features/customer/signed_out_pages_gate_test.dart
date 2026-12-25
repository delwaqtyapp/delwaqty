import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/favorite_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/product_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/favorites_page.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/orders_page.dart';
import 'package:delwaqty/features/customer/profile/presentation/pages/my_addresses_page.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_booking.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_review.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_review_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/my_service_bookings_page.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_reviews_page.dart';
import 'package:delwaqty/features/customer/home_services/domain/repositories/service_booking_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/my_reservations_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/gradient_background.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('signed-out favorites shows a sign-in gate, not an empty list', (
    tester,
  ) async {
    final favorites = _EmptyFavoritesRepository();
    final router = await _pump(
      tester,
      path: '/favorites',
      page: const FavoritesPage(),
      overrides: [
        authStateProvider.overrideWith(_SignedOutAuth.new),
        favoriteRepositoryProvider.overrideWithValue(favorites),
        serviceBookingRepositoryProvider.overrideWithValue(
          _EmptyBookingRepository(),
        ),
        merchantRepositoryProvider.overrideWithValue(
          _EmptyMerchantRepository(),
        ),
        productRepositoryProvider.overrideWithValue(_EmptyProductRepository()),
      ],
    );
    addTearDown(router.dispose);

    expect(favorites.reads, 0);
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.text('No favorites yet'), findsNothing);
    expect(find.text('Please log in to view your favorites'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    await _tapLoginAndExpectRoute(tester);
  });

  testWidgets(
    'signed-out reservations shows a sign-in gate, not an empty list',
    (tester) async {
      final router = await _pump(
        tester,
        path: '/my-reservations',
        page: const MyReservationsPage(),
        overrides: [authStateProvider.overrideWith(_SignedOutAuth.new)],
      );
      addTearDown(router.dispose);

      expect(find.text('No reservations yet'), findsNothing);
      expect(
        find.text('Please log in to view your reservations'),
        findsOneWidget,
      );
      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      await _tapLoginAndExpectRoute(tester);
    },
  );
  testWidgets(
    'signed-out service bookings shows a sign-in gate, not an empty list',
    (tester) async {
      final router = await _pump(
        tester,
        path: '/home-services/my-bookings',
        page: const MyServiceBookingsPage(),
        overrides: [
          authStateProvider.overrideWith(_SignedOutAuth.new),
          myServiceBookingsProvider.overrideWith(
            (ref) async => <ServiceBooking>[],
          ),
          myServiceReviewsProvider.overrideWith(
            (ref) async => <String, ServiceReview>{},
          ),
        ],
      );
      addTearDown(router.dispose);

      expect(find.text('No bookings yet'), findsNothing);
      expect(
        find.text('Please log in to view your service bookings'),
        findsOneWidget,
      );
      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      await _tapLoginAndExpectRoute(tester);
    },
  );
  testWidgets('signed-out orders shows a sign-in gate, not an empty list', (
    tester,
  ) async {
    final orders = _EmptyOrdersRepository();
    final router = await _pump(
      tester,
      path: '/orders',
      page: const OrdersPage(),
      overrides: [
        authStateProvider.overrideWith(_SignedOutAuth.new),
        orderRepositoryProvider.overrideWithValue(orders),
      ],
    );
    addTearDown(router.dispose);

    expect(find.text('No orders yet'), findsNothing);
    expect(find.text('Please log in to view your orders'), findsOneWidget);
    expect(orders.reads, 0);
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.byType(GradientBackground), findsNothing);
    expect(find.byType(FilledButton), findsOneWidget);
    await _tapLoginAndExpectRoute(tester);
  });

  testWidgets('signed-out addresses shows a sign-in gate, not an empty list', (
    tester,
  ) async {
    var addressReads = 0;
    final router = await _pump(
      tester,
      path: '/my-addresses',
      page: const MyAddressesPage(),
      overrides: [
        authStateProvider.overrideWith(_SignedOutAuth.new),
        myAddressesProvider.overrideWith((ref) async {
          addressReads++;
          return <Map<String, dynamic>>[];
        }),
      ],
    );
    addTearDown(router.dispose);

    expect(find.text('No saved addresses yet'), findsNothing);
    expect(
      find.text('Please log in to view your saved addresses'),
      findsOneWidget,
    );
    expect(addressReads, 0);
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    await _tapLoginAndExpectRoute(tester);
  });
}

Future<GoRouter> _pump(
  WidgetTester tester, {
  required String path,
  required Widget page,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: path,
    routes: [
      GoRoute(path: '/favorites', builder: (_, _) => page),
      GoRoute(path: '/my-reservations', builder: (_, _) => page),
      GoRoute(path: '/home-services/my-bookings', builder: (_, _) => page),
      GoRoute(path: '/orders', builder: (_, _) => page),
      GoRoute(path: '/my-addresses', builder: (_, _) => page),
      GoRoute(
        path: '/login',
        builder: (_, _) => const Scaffold(body: Text('Login route')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
      ),
    ),
  );
  await _pumpFrames(tester);
  return router;
}

Future<void> _tapLoginAndExpectRoute(WidgetTester tester) async {
  await tester.tap(find.byType(FilledButton));
  await _pumpFrames(tester);
  expect(find.text('Login route'), findsOneWidget);
}

Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
}

class _EmptyOrdersRepository implements OrderRepository {
  var reads = 0;

  @override
  Future<List<Order>> getOrders({
    Set<OrderStatus>? statuses,
    int limit = 20,
    int offset = 0,
  }) async {
    reads++;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedOutAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _EmptyFavoritesRepository implements FavoriteRepository {
  var reads = 0;

  @override
  Future<List<Favorite>> getFavorites({FavoriteType? type}) async {
    reads++;
    return const [];
  }

  @override
  Future<bool> isFavorite(String targetId, FavoriteType type) async => false;

  @override
  Future<void> toggleFavorite({
    required String targetId,
    required FavoriteType type,
  }) async {}
}

class _EmptyBookingRepository implements ServiceBookingRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyMerchantRepository implements MerchantRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyProductRepository implements ProductRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
