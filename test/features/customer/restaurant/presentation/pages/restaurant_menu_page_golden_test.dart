import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/product_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_menu_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../../../helpers/golden_harness.dart';

// Money strings in this file follow the owner's rule of 17:21 and his choice
// of per amount over uniform decimals at 17:25: a whole amount prints with no
// decimal point, an amount with any fraction prints exactly two. The goldens
// were regenerated when the formatter stopped padding whole amounts.

/// 721 (R4-09): the category chip row on the restaurant menu page had no golden
/// at all, so nothing rendered proved it paints. These goldens do: the row with
/// the All chip plus two categories, and the selected state reached by tapping
/// one, in Arabic light and dark.

const _categories = ['علب', 'أكياس'];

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

class _Products implements ProductRepository {
  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) async {
    if (categoryId == null || categoryId.trim().isEmpty) return _products;
    return _products.where((p) => p.categoryId == categoryId).toList();
  }

  @override
  Future<Product?> getProductById(String id) async => null;

  @override
  Future<List<Product>> getFeaturedProducts(String merchantId) async => [];

  @override
  Future<List<String>> getProductCategories(String merchantId) async =>
      _categories;

  @override
  Future<List<Product>> searchProducts(
    String query, {
    String? merchantId,
  }) async => [];
}

/// The theme's appBarTheme sets an explicit titleTextStyle, which does not
/// inherit the theme's fontFamily, so the test font has no Arabic glyphs and the
/// title paints as boxes. The app itself falls back to the platform font; here
/// the loaded Cairo font is named explicitly so the golden shows the title the
/// way a phone shows it.
ThemeData _themed({required bool dark}) {
  final base = dark
      ? AppTheme.darkTheme(fontFamily: 'Cairo')
      : AppTheme.lightTheme(fontFamily: 'Cairo');
  return base.copyWith(
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
  );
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
    required Locale locale,
    required bool dark,
  }) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [productRepositoryProvider.overrideWithValue(_Products())],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: _themed(dark: false),
          darkTheme: _themed(dark: true),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: const RestaurantMenuPage(
            merchantId: 'm1',
            merchantName: 'شومصر ShowMasr',
          ),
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

  final variants = <String, ({Locale locale, bool dark})>{
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  for (final e in variants.entries) {
    testWidgets('menu chips ${e.key}', (tester) async {
      await pumpApp(tester, locale: e.value.locale, dark: e.value.dark);
      // The row itself, not just the code that builds it.
      expect(find.text(_categories.first), findsOneWidget);
      expect(find.text(_categories.last), findsOneWidget);
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/restaurant_menu_chips_${e.key}.png'),
      );
      // The selected state, reached by a real tap.
      await tester.tap(find.text(_categories.last));
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile(
          'goldens/restaurant_menu_chips_selected_${e.key}.png',
        ),
      );
    });
  }
}
