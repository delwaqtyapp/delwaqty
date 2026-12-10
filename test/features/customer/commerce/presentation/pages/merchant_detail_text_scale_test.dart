// The shop page's offer cards must fit at a large text scale.
//
// Measured before this fix, on the shop page with a discounted product:
//   at 360dp, Arabic, text scale 2.0 - "RenderFlex overflowed by 32 pixels on the
//   bottom" from the card's Column, and 11 pixels on the right from the price Row;
//   at 320dp, English, text scale 2.0 - the same 32 pixels, and 16 on the right.
// The card is an 84dp image over a Column with the name and the price, and the
// strip around it was a fixed 140dp, so the text doubled and the strip did not.
// The price row could not fit the price and its struck-through original in 130dp.
//
// This is the assertion that keeps it fixed: no overflow at either configuration,
// and both numbers still on screen. A price row that clips is the one thing on a
// shop page a customer has to read.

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
    originalPrice: 750,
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
  }) async => _products;
  @override
  Future<Product?> getProductById(String id) async => null;
  @override
  Future<List<Product>> getFeaturedProducts(String merchantId) async => [];
  @override
  Future<List<String>> getProductCategories(String merchantId) async => [
    'علب',
    'أكياس',
  ];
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

void main() {
  // The Cairo font is what the app ships and what the finding was measured with.
  // Without it the test font stands in, every glyph is a square, and rows overflow
  // for a reason the customer never sees.
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  Future<void> pumpShop(
    WidgetTester tester, {
    required Size size,
    required Locale locale,
    required double textScale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          merchantRepositoryProvider.overrideWithValue(_Merchants()),
          productRepositoryProvider.overrideWithValue(_Products()),
          catalogCategoryRepositoryProvider.overrideWithValue(_Categories()),
          reviewRepositoryProvider.overrideWithValue(_Reviews()),
          cartRepositoryProvider.overrideWithValue(_Cart()),
          cartProvider.overrideWith(_EmptyCart.new),
        ],
        child: MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const MerchantDetailPage(merchantId: 'm1'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final c in <({String name, Size size, Locale locale, double scale})>[
    (
      name: '360dp Arabic at 2x',
      size: const Size(360, 1400),
      locale: const Locale('ar'),
      scale: 2.0,
    ),
    (
      name: '320dp English at 2x',
      size: const Size(320, 1400),
      locale: const Locale('en'),
      scale: 2.0,
    ),
  ]) {
    testWidgets('the shop page does not overflow: ${c.name}', (tester) async {
      await pumpShop(
        tester,
        size: c.size,
        locale: c.locale,
        textScale: c.scale,
      );

      expect(
        tester.takeException(),
        isNull,
        reason: '${c.name}: the shop page overflowed',
      );
      expect(find.textContaining('550'), findsWidgets);
      expect(find.textContaining('750'), findsWidgets);
    });
  }
}
