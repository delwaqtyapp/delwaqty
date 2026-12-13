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
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_share_sheet.dart';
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
  _Products({List<Product>? products, this.categories})
    : products = products ?? _products;

  final List<Product> products;
  final List<String>? categories;

  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async => categoryId == null
      ? products
      : products.where((p) => p.categoryId == categoryId).toList();
  @override
  Future<Product?> getProductById(String id) async => null;
  @override
  Future<List<Product>> getFeaturedProducts(String merchantId) async => [];
  @override
  Future<List<String>> getProductCategories(String merchantId) async {
    if (categories != null) return categories!;
    final seen = <String>{};
    for (final product in products) {
      if (product.categoryId.trim().isNotEmpty) {
        seen.add(product.categoryId.trim());
      }
    }
    return seen.toList()..sort();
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

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    required Widget home,
    required Locale locale,
    required bool dark,
    ProductRepository? productRepository,
  }) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          merchantRepositoryProvider.overrideWithValue(_Merchants()),
          productRepositoryProvider.overrideWithValue(
            productRepository ?? _Products(),
          ),
          catalogCategoryRepositoryProvider.overrideWithValue(_Categories()),
          reviewRepositoryProvider.overrideWithValue(_Reviews()),
          cartRepositoryProvider.overrideWithValue(_Cart()),
          cartProvider.overrideWith(_EmptyCart.new),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          darkTheme: AppTheme.darkTheme(fontFamily: 'Cairo'),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: home,
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('capture'),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> revealMenu(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> scrollToText(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
  }

  final variants = <String, ({Locale locale, bool dark})>{
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  for (final e in variants.entries) {
    testWidgets('share sheet ${e.key}', (tester) async {
      await pumpApp(
        tester,
        home: const MerchantDetailPage(merchantId: 'm1'),
        locale: e.value.locale,
        dark: e.value.dark,
      );
      // Precache the genie asset so the golden renders it deterministically.
      await tester.runAsync(() async {
        final context = tester.element(find.byType(MerchantDetailPage));
        await precacheImage(
          const AssetImage('assets/egypt/genie/scene_carry_order.webp'),
          context,
        );
      });
      final context = tester.element(find.byType(MerchantDetailPage));
      showMerchantShareSheet(context, _merchant);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(storeShareLink('m1')), findsOneWidget);
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/merchant_share_sheet_${e.key}.png'),
      );
    });

    testWidgets('store page ${e.key}', (tester) async {
      await pumpApp(
        tester,
        home: const MerchantDetailPage(merchantId: 'm1'),
        locale: e.value.locale,
        dark: e.value.dark,
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/merchant_store_top_${e.key}.png'),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/merchant_store_menu_${e.key}.png'),
      );
      // The chip row's selected state: tapping a category chip is the only way
      // to reach it, so the golden is taken after a real tap rather than from a
      // fixture that fakes the state.
      await tester.tap(find.text('أكياس'));
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/merchant_store_menu_selected_${e.key}.png'),
      );
    });
  }

  testWidgets('search empty state explains what to try next', (tester) async {
    await pumpApp(
      tester,
      home: const MerchantDetailPage(merchantId: 'm1'),
      locale: const Locale('ar'),
      dark: false,
    );
    await tester.ensureVisible(find.byType(TextField));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'منتج-مش-موجود-xyz');
    await tester.pump();
    await scrollToText(tester, 'لا توجد نتائج');
    expect(find.text('لا توجد نتائج'), findsOneWidget);
    expect(
      find.text('جرّب مصطلح بحث مختلف أو تصفح الفئات.'),
      findsOneWidget,
    );
  });

  testWidgets('empty category state names the category problem', (
    tester,
  ) async {
    await pumpApp(
      tester,
      home: const MerchantDetailPage(merchantId: 'm1'),
      locale: const Locale('ar'),
      dark: false,
      productRepository: _Products(
        categories: const ['تصنيف فاضي', 'علب', 'أكياس'],
      ),
    );
    await revealMenu(tester);
    await tester.tap(find.text('تصنيف فاضي'));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    await scrollToText(tester, 'لا توجد منتجات في هذا التصنيف');
    expect(find.text('لا توجد منتجات في هذا التصنيف'), findsOneWidget);
    expect(find.text('تصفح القائمة الكاملة'), findsOneWidget);
    expect(find.text('لا توجد بيانات'), findsNothing);
  });

  testWidgets('merchant with no products state is not generic', (
    tester,
  ) async {
    await pumpApp(
      tester,
      home: const MerchantDetailPage(merchantId: 'm1'),
      locale: const Locale('ar'),
      dark: false,
      productRepository: _Products(products: const [], categories: const []),
    );
    await scrollToText(tester, 'لم يتم العثور على منتجات');
    expect(find.text('لم يتم العثور على منتجات'), findsOneWidget);
    expect(find.text('تصفح المتاجر'), findsOneWidget);
    expect(find.text('لا توجد بيانات'), findsNothing);
  });

}
