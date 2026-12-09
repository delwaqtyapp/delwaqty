// The shop page's states, measured on the narrowest phone the app supports:
// 320dp, Arabic, the real theme and the real font. A state that renders below
// the first screen is a state the customer has to go looking for, so each one
// is measured against the fold rather than eyeballed in a frame.
import 'dart:async';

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
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

import '../../../../../helpers/golden_harness.dart';

final _merchant = Merchant(
  id: 'm1',
  name: 'شومصر ShowMasr',
  type: MerchantType.grocery,
  latitude: 30.1,
  longitude: 31.2,
  address: 'شارع محمد فريد، حلوان',
  city: 'القاهرة',
  rating: 5,
  ratingCount: 0,
  description: 'متخصصون في جميع انواع الدعايه و التغليف',
  estimatedDeliveryMinutes: 30,
  deliveryFee: 15,
  minimumOrder: 0,
  createdAt: DateTime(2026),
);

final _products = [
  Product(
    id: 'p1',
    merchantId: 'm1',
    categoryId: 'علب',
    name: '50 بوكس 12.5*12.5*5 ايتاب معالج مقوي',
    price: 550,
    createdAt: DateTime(2026),
  ),
  Product(
    id: 'p2',
    merchantId: 'm1',
    categoryId: 'أكياس',
    name: 'علب كرتون للتغليف',
    price: 120,
    originalPrice: 150,
    createdAt: DateTime(2026),
  ),
];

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

class _Products implements ProductRepository {
  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async => const <Product>[];
  @override
  Future<Product?> getProductById(String id) async => null;
  @override
  Future<List<Product>> getFeaturedProducts(String merchantId) async => [];
  @override
  Future<List<String>> getProductCategories(String merchantId) async {
    return const <String>[];
  }

  @override
  Future<List<Product>> searchProducts(
    String query, {
    String? merchantId,
  }) async => [];
}

class _Categories implements CatalogCategoryRepository {
  @override
  Future<List<CatalogCategory>> getCategories(String merchantId) async => [];
  @override
  Future<CatalogCategory?> getCategoryById(String id) async => null;
}

class _Reviews implements ReviewRepository {
  @override
  Future<List<Review>> getMerchantReviews(
    String merchantId, {
    int? limit,
    int? offset,
  }) async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Cart implements CartRepository {
  @override
  Future<Cart?> getCurrentCart() async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _EmptyCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => const [];
}

class _DownMerchants implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async =>
      throw StateError('network down');
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('network down');
}

class _PendingMerchants implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) => Completer<Merchant?>().future;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Populated extends _Products {
  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async => _products;
  @override
  Future<List<String>> getProductCategories(String merchantId) async => ['علب'];
}

class _PendingProducts extends _Products {
  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) => Completer<List<Product>>().future;
  @override
  Future<List<String>> getProductCategories(String merchantId) async => ['علب'];
}

class _DownProductsButCats extends _Products {
  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async => throw StateError('network down');
  @override
  Future<List<String>> getProductCategories(String merchantId) async => ['علب'];
}

class _DownProductsAndCats extends _Products {
  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async => throw StateError('network down');
  @override
  Future<List<String>> getProductCategories(String merchantId) async =>
      throw StateError('network down');
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  /// 320dp wide, 900dp tall: the narrowest phone the app supports. Every line
  /// the header spends here is a line the state below it loses.
  const fold = 900.0;

  Future<void> pumpShop(
    WidgetTester tester, {
    MerchantRepository? merchants,
    ProductRepository? products,
    double scale = 1.0,
  }) async {
    setGoldenViewport(tester, size: const Size(320, 900));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          merchantRepositoryProvider.overrideWithValue(
            merchants ?? _Merchants(),
          ),
          productRepositoryProvider.overrideWithValue(products ?? _Products()),
          catalogCategoryRepositoryProvider.overrideWithValue(_Categories()),
          reviewRepositoryProvider.overrideWithValue(_Reviews()),
          cartRepositoryProvider.overrideWithValue(_Cart()),
          cartProvider.overrideWith(_EmptyCart.new),
        ],
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
            home: const MerchantDetailPage(merchantId: 'm1'),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  for (final scale in <double>[1.0, 2.0]) {
    final label = scale == 1.0 ? '1x' : '2x';

    testWidgets('empty: the state ends above the fold at $label', (
      tester,
    ) async {
      await pumpShop(tester, scale: scale);

      final empty = find.byType(PremiumEmptyState);
      expect(empty, findsOneWidget);
      expect(
        tester.getRect(empty).bottom,
        lessThanOrEqualTo(fold),
        reason: 'the empty state has to be on the first screen at $label',
      );
      // A shop with nothing to sell has no category chips, and there is
      // nothing to retry - the fetch succeeded and returned nothing.
      expect(find.text('الكل'), findsNothing);
      expect(find.text('إعادة المحاولة'), findsNothing);
      // The compact header: the description is dropped in the states below
      // the populated one.
      expect(find.text(_merchant.description!), findsNothing);
    });

    testWidgets('products failed: the panel and its retry end above the fold '
        'at $label', (tester) async {
      await pumpShop(tester, products: _DownProductsButCats(), scale: scale);

      final panel = find.byType(ErrorState);
      expect(panel, findsOneWidget);
      expect(
        tester.getRect(panel).bottom,
        lessThanOrEqualTo(fold),
        reason: 'the failure panel has to be on the first screen at $label',
      );
      // The retry is the one control in this state; it is the reason the line
      // exists at all.
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      // The illustration is the only element here that is not doing work, so
      // it is the one that goes.
      expect(tester.widget<ErrorState>(panel).showArt, isFalse);
      expect(find.byType(GenieArt), findsNothing);
      // Failure is not emptiness: no chips, and the strip is absent rather
      // than disabled or moved.
      expect(find.text('الكل'), findsNothing);
      expect(find.byType(PremiumEmptyState), findsNothing);
    });
  }

  testWidgets('loading: the merchant is drawn and the catalog shimmers', (
    tester,
  ) async {
    await pumpShop(tester, products: _PendingProducts());

    expect(find.byType(ShimmerCard), findsNWidgets(3));
    // The header is already on screen while the products are in flight: the
    // shop is known, only its catalog is not.
    expect(find.text(_merchant.name), findsOneWidget);
    expect(find.byType(ErrorState), findsNothing);
    expect(find.byType(PremiumEmptyState), findsNothing);
  });

  testWidgets('a filter change is not a new page: no shimmer, no jump to the '
      'top', (tester) async {
    await pumpShop(tester, products: _Populated());

    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -700),
    );
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(scrollable.position.pixels, greaterThan(0));

    await tester.tap(find.text('علب').first);
    await tester.pump();
    // The page-level loading panel belongs to the first load. Drawing it over
    // a list the customer is already reading collapses the scroll extent and
    // throws them back to the top of the shop.
    expect(find.byType(ShimmerCard), findsNothing);

    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(
      scrollable.position.pixels,
      greaterThan(0),
      reason: 'a category tap must not send the customer back to the top',
    );
  });

  testWidgets('populated: the header keeps its description and the chips', (
    tester,
  ) async {
    await pumpShop(tester, products: _Populated());

    expect(find.text(_merchant.description!), findsOneWidget);
    expect(find.text('الكل'), findsWidgets);
    expect(find.byType(ShimmerCard), findsNothing);
    expect(find.byType(ErrorState), findsNothing);
    expect(find.byType(PremiumEmptyState), findsNothing);
  });
}
