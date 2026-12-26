// A failed load must not read as "no results", and must offer the press its
// copy asks for (#1576, #1528).
//
// Two surfaces were still live on master e7294ed3 while their neighbours had
// been fixed:
//  * the restaurant menu error state said "try again" with no retry control
//    (offers/reviews/home already carry one), and a failed categories read
//    vanished into an empty chip row;
//  * the shop page started its products/categories/reviews futures in
//    initState but only attached them to FutureBuilders inside the
//    loaded-merchant branch, so a rejection landing before the merchant
//    resolved reached the zone unhandled (#1528).
//
// RED BEFORE THE FIX: the menu test finds no FilledButton inside ErrorState,
// and the shop test fails with the unhandled StateError as an asynchronous
// exception. GREEN AFTER: both render an error state with a working retry
// and nothing throws.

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
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_menu_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:delwaqty/shared/widgets/inline_retry_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

final _merchant = Merchant(
  id: 'm1',
  name: 'ShowMasr',
  type: MerchantType.grocery,
  latitude: 30.1,
  longitude: 31.2,
  address: 'Cairo',
  city: 'Cairo',
  rating: 5,
  ratingCount: 0,
  estimatedDeliveryMinutes: 30,
  deliveryFee: 15,
  minimumOrder: 0,
  createdAt: DateTime(2026),
);

class _Merchants implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => _merchant;
  @override
  Future<List<Merchant>> getMerchants({
    MerchantType? type,
    String? city,
    bool? isOpenNow,
    dynamic filter,
    int limit = 20,
    int offset = 0,
  }) async => [];
  @override
  Future<List<NearbyMerchant>> getNearbyMerchants({
    required double latitude,
    required double longitude,
    int limit = 20,
  }) async => [];
  @override
  Future<List<Merchant>> getFeaturedMerchants() async => [];
  @override
  Future<List<Merchant>> searchMerchants(String query) async => [];
  @override
  Future<List<Merchant>> getMerchantsByType(MerchantType type) async => [];
  @override
  Future<Map<String, FulfillmentType>> getFulfillmentTypes(
    Set<String> merchantIds,
  ) async => {};
}

/// Every product read fails at once, the way a dropped connection behaves.
class _DownProducts implements ProductRepository {
  int productCalls = 0;
  int categoryCalls = 0;

  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async {
    productCalls++;
    throw StateError('network down');
  }

  @override
  Future<Product?> getProductById(String id) async =>
      throw StateError('network down');
  @override
  Future<List<Product>> getFeaturedProducts(String merchantId) async =>
      throw StateError('network down');
  @override
  Future<List<String>> getProductCategories(String merchantId) async {
    categoryCalls++;
    throw StateError('network down');
  }

  @override
  Future<List<Product>> searchProducts(
    String query, {
    String? merchantId,
  }) async => throw StateError('network down');
}

class _DownReviews implements ReviewRepository {
  @override
  Future<List<Review>> getMerchantReviews(
    String merchantId, {
    int? limit,
    int? offset,
  }) async => throw StateError('network down');
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('network down');
}

class _NoCategories implements CatalogCategoryRepository {
  @override
  Future<List<CatalogCategory>> getCategories(String merchantId) async => [];
  @override
  Future<CatalogCategory?> getCategoryById(String id) async => null;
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

Widget _app(Widget home, List<Override> overrides) {
  return ProviderScope(
    // Riverpod retries a failed provider on a backoff, which would keep
    // reading while these tests count. One failure, one retry, counted.
    retry: (count, error) => null,
    overrides: overrides,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: home,
    ),
  );
}

void main() {
  testWidgets('a failed menu read offers a retry, and the retry re-reads', (
    tester,
  ) async {
    final repo = _DownProducts();
    await tester.pumpWidget(
      _app(const RestaurantMenuPage(merchantId: 'm1'), [
        productRepositoryProvider.overrideWithValue(repo),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsOneWidget);
    // The categories failure is named too, not swallowed into no chips.
    expect(find.byType(InlineRetryNotice), findsOneWidget);
    final retry = find.descendant(
      of: find.byType(ErrorState),
      matching: find.byType(FilledButton),
    );
    expect(retry, findsOneWidget, reason: 'a dead end is not an error state');

    final before = repo.productCalls;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(
      repo.productCalls,
      greaterThan(before),
      reason: 'the retry reads again',
    );
  });

  testWidgets(
    'shop loads, products fail: error state with retry, nothing unhandled',
    (tester) async {
      final repo = _DownProducts();
      await tester.pumpWidget(
        _app(const MerchantDetailPage(merchantId: 'm1'), [
          merchantRepositoryProvider.overrideWithValue(_Merchants()),
          productRepositoryProvider.overrideWithValue(repo),
          catalogCategoryRepositoryProvider.overrideWithValue(
            _NoCategories(),
          ),
          reviewRepositoryProvider.overrideWithValue(_DownReviews()),
          cartRepositoryProvider.overrideWithValue(_NoCart()),
          cartProvider.overrideWith(_EmptyCart.new),
        ]),
      );
      await tester.pumpAndSettle();

      // Reaching here without the test framework reporting an asynchronous
      // StateError is the #1528 assertion: the rejections were observed.
      expect(find.byType(ErrorState), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(ErrorState).first,
          matching: find.byType(FilledButton),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
