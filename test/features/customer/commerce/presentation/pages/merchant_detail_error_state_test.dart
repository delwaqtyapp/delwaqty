// A shop page whose merchant fetch fails must show a state the customer can act
// on, and must not throw while doing it.
//
// The defect this pins was found by using the app rather than reading it: with the
// merchant fetch failing, the shop page threw an uncaught "Bad state: network down"
// on top of whatever it rendered. The cause is in the page, not the repository:
// initState starts five futures, and four of them (products, categories, the
// filtered list, reviews) are only ever attached to a FutureBuilder inside the
// loaded-shop branch. When the merchant fails, that branch is never built, those
// four reject with nobody listening, and the rejection reaches the zone as an
// unhandled exception.
//
// RED BEFORE THE FIX: the unhandled rejection fails this test as an asynchronous
// exception. GREEN AFTER: the page renders its error state with a retry, and the
// retry can be tapped without throwing again.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/catalog_category.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/nearby_merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/review.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/catalog_category_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/product_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/review_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/merchant_detail_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';

/// Every call fails, the way a shop page behaves when the network is down.
StateError _down() => StateError('network down');

class _DownMerchants implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => throw _down();
  @override
  Future<List<Merchant>> getMerchants({
    MerchantType? type,
    String? city,
    bool? isOpenNow,
    dynamic filter,
    int limit = 20,
    int offset = 0,
  }) async => throw _down();
  @override
  Future<List<NearbyMerchant>> getNearbyMerchants({
    required double latitude,
    required double longitude,
    int limit = 20,
  }) async => throw _down();
  @override
  Future<List<Merchant>> getFeaturedMerchants() async => throw _down();
  @override
  Future<List<Merchant>> searchMerchants(String query) async => throw _down();
  @override
  Future<List<Merchant>> getMerchantsByType(MerchantType type) async =>
      throw _down();
  @override
  Future<Map<String, FulfillmentType>> getFulfillmentTypes(
    Set<String> merchantIds,
  ) async => throw _down();
}

class _DownProducts implements ProductRepository {
  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async => throw _down();
  @override
  Future<Product?> getProductById(String id) async => throw _down();
  @override
  Future<List<Product>> getFeaturedProducts(String merchantId) async =>
      throw _down();
  @override
  Future<List<String>> getProductCategories(String merchantId) async =>
      throw _down();
  @override
  Future<List<Product>> searchProducts(
    String query, {
    String? merchantId,
  }) async => throw _down();
}

class _DownReviews implements ReviewRepository {
  @override
  Future<List<Review>> getMerchantReviews(
    String merchantId, {
    int? limit,
    int? offset,
  }) async => throw _down();
  @override
  dynamic noSuchMethod(Invocation invocation) => throw _down();
}

class _NoCategories implements CatalogCategoryRepository {
  @override
  Future<List<CatalogCategory>> getCategories(String merchantId) async =>
      throw _down();
  @override
  Future<CatalogCategory?> getCategoryById(String id) async => throw _down();
}

class _NoCart implements CartRepository {
  @override
  Future<Cart?> getCurrentCart() async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _EmptyCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => const [];
}

void main() {
  Future<void> pumpFailingShop(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          merchantRepositoryProvider.overrideWithValue(_DownMerchants()),
          productRepositoryProvider.overrideWithValue(_DownProducts()),
          catalogCategoryRepositoryProvider.overrideWithValue(_NoCategories()),
          reviewRepositoryProvider.overrideWithValue(_DownReviews()),
          cartRepositoryProvider.overrideWithValue(_NoCart()),
          cartProvider.overrideWith(_EmptyCart.new),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(),
          home: const MerchantDetailPage(merchantId: 'm1'),
        ),
      ),
    );
    // Let every future settle: the merchant fails, and so do the four that the
    // loaded-shop branch would have attached.
    await tester.pumpAndSettle();
  }

  testWidgets('a failing merchant fetch shows an error state, not a crash', (
    tester,
  ) async {
    await pumpFailingShop(tester);

    expect(
      tester.takeException(),
      isNull,
      reason: 'the shop page threw while rendering its own error state',
    );
    expect(find.byType(ErrorState), findsOneWidget);
    expect(
      find.byType(FilledButton),
      findsOneWidget,
      reason: 'the error state must offer the customer a retry',
    );
  });

  testWidgets('the retry on that error state does not throw either', (
    tester,
  ) async {
    await pumpFailingShop(tester);

    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(ErrorState), findsOneWidget);
  });
}
