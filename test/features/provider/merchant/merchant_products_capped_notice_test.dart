import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/provider/merchant/domain/entities/merchant_order.dart';
import 'package:delwaqty/features/provider/merchant/domain/entities/merchant_stats.dart';
import 'package:delwaqty/features/provider/merchant/domain/repositories/merchant_dashboard_repository.dart';
import 'package:delwaqty/features/provider/merchant/domain/repositories/merchant_products_counter.dart';
import 'package:delwaqty/features/provider/merchant/merchant_module.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_products_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

/// A repository that cannot count: the shape every existing fake has.
class _PlainRepo implements MerchantDashboardRepository {
  _PlainRepo(this.products);

  final List<Map<String, dynamic>> products;

  @override
  Future<MerchantStats> getMerchantStats(String merchantId) async =>
      const MerchantStats();

  @override
  Future<List<MerchantOrder>> getMerchantOrders(
    String merchantId, {
    String? status,
    int limit = 20,
    int offset = 0,
  }) async => const [];

  @override
  Future<Map<String, dynamic>> updateOrderStatus(
    String orderId,
    String status,
  ) async => {'ok': true};

  @override
  Future<List<Map<String, dynamic>>> getMerchantProducts(
    String merchantId,
  ) async => products;

  @override
  Future<void> createProduct(
    String merchantId,
    Map<String, dynamic> product,
  ) async {}

  @override
  Future<void> updateProduct(
    String productId,
    Map<String, dynamic> product,
  ) async {}

  @override
  Future<void> deleteProduct(String productId) async {}
}

/// The same repository plus the count the products screen needs.
class _CountingRepo extends _PlainRepo implements MerchantProductsCounter {
  _CountingRepo(super.products, this.total);

  final int total;
  int countCalls = 0;

  @override
  Future<int> getMerchantProductsCount(String merchantId) async {
    countCalls++;
    return total;
  }
}

Map<String, dynamic> _product(String id, String name) => {
  'id': id,
  'name': name,
  'price': 10,
  'is_available': true,
};

void main() {
  final ar = AppLocalizationsAr();
  final en = AppLocalizationsEn();

  Future<SharedPreferencesService> prefs() async {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferencesService(await SharedPreferences.getInstance());
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    required List<Map<String, dynamic>> products,
    required int? count,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(await prefs()),
          providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
          merchantProductsProvider.overrideWith((ref) async => products),
          merchantProductsCountProvider.overrideWith((ref) async => count),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const MerchantProductsPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    // Let the card fade-in timers drain so the test ends with none pending.
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a capped list says how many products it is not showing', (
    tester,
  ) async {
    await pumpPage(
      tester,
      products: [_product('1', 'شاي'), _product('2', 'قهوة')],
      count: 2431,
    );

    expect(find.text(ar.merchantProductsCappedNotice(2, 2431)), findsOneWidget);
    expect(find.text('شاي'), findsOneWidget);
    expect(find.text('قهوة'), findsOneWidget);
  });

  testWidgets('a complete list says nothing about a cap', (tester) async {
    await pumpPage(
      tester,
      products: [_product('1', 'شاي'), _product('2', 'قهوة')],
      count: 2,
    );

    expect(find.textContaining('غير محمّل'), findsNothing);
    expect(find.text('شاي'), findsOneWidget);
  });

  testWidgets('an unmeasured total never becomes a number on screen', (
    tester,
  ) async {
    await pumpPage(tester, products: [_product('1', 'شاي')], count: null);

    expect(find.textContaining('غير محمّل'), findsNothing);
    expect(find.text('شاي'), findsOneWidget);
  });

  test('the count provider asks the repository that can count', () async {
    final repo = _CountingRepo([_product('1', 'شاي')], 2431);
    final container = ProviderContainer(
      overrides: [
        providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
        merchantDashboardRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);

    expect(await container.read(merchantProductsCountProvider.future), 2431);
    expect(repo.countCalls, 1);
  });

  test('a repository that cannot count yields no total at all', () async {
    final repo = _PlainRepo([_product('1', 'شاي')]);
    final container = ProviderContainer(
      overrides: [
        providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
        merchantDashboardRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);

    expect(await container.read(merchantProductsCountProvider.future), isNull);
  });

  test('the notice reads the same sentence in both languages', () {
    expect(
      en.merchantProductsCappedNotice(1000, 2431),
      'Showing 1000 of 2431 products. The rest are not loaded on this screen yet.',
    );
    expect(ar.merchantProductsCappedNotice(1000, 2431), contains('1000'));
    expect(ar.merchantProductsCappedNotice(1000, 2431), contains('2431'));
  });
}
