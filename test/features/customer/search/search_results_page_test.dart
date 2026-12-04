import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/product_repository.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/search/presentation/pages/search_results_page.dart';
import 'package:delwaqty/features/customer/search/search_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _FakeProductRepository implements ProductRepository {
  @override
  Future<List<Product>> searchProducts(
    String query, {
    String? merchantId,
  }) async => [
    Product(
      id: 'p1',
      merchantId: 'm1',
      categoryId: 'c1',
      name: 'Veggie Pizza',
      price: 85,
      createdAt: DateTime(2024),
    ),
  ];

  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) => throw UnimplementedError();

  @override
  Future<Product?> getProductById(String id) => throw UnimplementedError();

  @override
  Future<List<Product>> getFeaturedProducts(String merchantId) =>
      throw UnimplementedError();
}

void main() {
  testWidgets('V1-010: /search opens search results, not the cart', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, state) => const Scaffold(body: Text('home')),
        ),
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) => navigationShell,
          branches: [SearchModule().buildBranch()!],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeCategoriesProvider.overrideWith(
            (ref) async => const <PlatformCategory>[],
          ),
          discoveryEntriesProvider.overrideWith(
            (ref) async => const <DiscoveryEntry>[],
          ),
          nearbyMerchantsProvider.overrideWith(
            (ref) async => const <Merchant>[],
          ),
          productRepositoryProvider.overrideWithValue(_FakeProductRepository()),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Still on the home stub: the route has not built the results page.
    expect(find.byType(SearchResultsPage), findsNothing);
    expect(find.text('home'), findsOneWidget);

    // The route builds the results page (before this fix it built CartPage).
    // Coming from another location, `go` with `extra` builds a fresh page
    // carrying the query; going to the same location would not rebuild.
    router.go('/search', extra: 'pizza');
    await tester.pumpAndSettle();

    expect(find.byType(SearchResultsPage), findsOneWidget);

    // The query the home panel passes in `extra` lands in the search field,
    // and the product search runs for it.
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, 'pizza');
    expect(find.text('Veggie Pizza'), findsOneWidget);
  });
}
