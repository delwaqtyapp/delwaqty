import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/review.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/search_filter.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/product_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/review_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/merchant_detail_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';

/// #1554: tapping a category chip recreated the filtered-products future
/// and the grid's FutureBuilder answered `waiting` with a spinner in place
/// of the whole grid. The scroll extent collapsed under the customer, the
/// offset was clamped, and they landed back at the top of the page.
///
/// The fix keeps the previous list on screen while the new one loads
/// (spinner only when there is no data yet), so the extent — and the
/// customer's place in it — survives the tap.
void main() {
  Future<void> pumpPage(
    WidgetTester tester,
    _FakeProductRepository productRepository,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          merchantRepositoryProvider.overrideWithValue(
            _FakeMerchantRepository(),
          ),
          productRepositoryProvider.overrideWithValue(productRepository),
          reviewRepositoryProvider.overrideWithValue(_FakeReviewRepository()),
          authStateProvider.overrideWith(_FakeAuth.new),
          activeCartsProvider.overrideWithValue(const []),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const MerchantDetailPage(merchantId: _merchantId),
        ),
      ),
    );
    await tester.pump();
    // Flush the page's AnimatedFadeIn delays/animations.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
  }

  testWidgets(
    'category tap keeps the old grid and the scroll offset while loading',
    (tester) async {
      final categoryGate = Completer<List<Product>>();
      await pumpPage(
        tester,
        _FakeProductRepository(categoryGate: categoryGate),
      );

      // Positive controls: the page and the unfiltered grid really rendered.
      expect(find.text('CatB'), findsOneWidget);
      expect(find.text('Product 01'), findsOneWidget);
      expect(find.byType(AppLoaderCircular), findsNothing);

      final scrollable = find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;

      // Scroll down until the chip sits 200dp from the top: deep enough
      // that a collapsed extent would clamp the offset, chip still tappable.
      for (var i = 0; i < 3; i++) {
        final dy = tester.getCenter(find.text('CatB')).dy;
        if ((dy - 200).abs() < 2) break;
        position.jumpTo(position.pixels + dy - 200);
        await tester.pump();
      }
      final offsetBefore = position.pixels;
      expect(
        offsetBefore,
        greaterThan(200),
        reason: 'positive control: the page did not scroll deep enough',
      );
      expect(tester.getCenter(find.text('CatB')).dy, closeTo(200, 2));

      await tester.tap(find.text('CatB'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The filtered future is still pending: the old list must stay on
      // screen, with no grid spinner and no scroll jump.
      expect(
        find.byType(AppLoaderCircular),
        findsNothing,
        reason: 'a spinner replaced the grid while the category loaded',
      );
      expect(
        find.text('Product 01'),
        findsOneWidget,
        reason: 'the previous product list vanished while loading',
      );
      expect(
        position.pixels,
        closeTo(offsetBefore, 1),
        reason: 'the category tap moved the customer (scroll collapse)',
      );

      categoryGate.complete(_filteredProducts);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Filtered 01'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('first load still shows the grid spinner', (tester) async {
    final initialGate = Completer<List<Product>>();
    await pumpPage(
      tester,
      _FakeProductRepository(initialFilteredGate: initialGate),
    );

    expect(find.byType(AppLoaderCircular), findsOneWidget);
    expect(find.text('Product 01'), findsNothing);

    initialGate.complete(_products);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Product 01'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

const _merchantId = 'merchant-category-tap';

final _merchant = Merchant(
  id: _merchantId,
  name: 'Test Grocery',
  type: MerchantType.grocery,
  latitude: 30.04,
  longitude: 31.24,
  rating: 4.5,
  ratingCount: 10,
  isOpenNow: true,
  estimatedDeliveryMinutes: 30,
  deliveryFee: 10,
  minimumOrder: 50,
  createdAt: DateTime.utc(2026),
);

Product _product(int index, {String categoryId = 'CatA', String? name}) =>
    Product(
      id: 'product-$categoryId-$index',
      merchantId: _merchantId,
      categoryId: categoryId,
      name: name ?? 'Product ${index.toString().padLeft(2, '0')}',
      price: 25,
      createdAt: DateTime.utc(2026),
    );

final _products = [for (var i = 1; i <= 20; i++) _product(i)];

final _filteredProducts = [
  _product(1, categoryId: 'CatB', name: 'Filtered 01'),
  _product(2, categoryId: 'CatB', name: 'Filtered 02'),
];

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _FakeMerchantRepository implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => _merchant;

  @override
  Future<List<Merchant>> getMerchants({
    MerchantType? type,
    String? city,
    bool? isOpenNow,
    SearchFilter? filter,
    int limit = 20,
    int offset = 0,
  }) async => [_merchant];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FakeProductRepository implements ProductRepository {
  _FakeProductRepository({this.categoryGate, this.initialFilteredGate});

  /// Held open so a category tap stays in the loading state.
  final Completer<List<Product>>? categoryGate;

  /// Held open so the first filtered load stays in the loading state. The
  /// page asks for the unfiltered list twice at init (offers/popular, then
  /// the grid); only the grid's call is gated.
  final Completer<List<Product>>? initialFilteredGate;

  int _unfilteredCalls = 0;

  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) {
    if (categoryId != null) return categoryGate!.future;
    _unfilteredCalls++;
    if (_unfilteredCalls == 2 && initialFilteredGate != null) {
      return initialFilteredGate!.future;
    }
    return Future.value(_products);
  }

  @override
  Future<List<String>> getProductCategories(String merchantId) async => const [
    'CatA',
    'CatB',
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FakeReviewRepository implements ReviewRepository {
  @override
  Future<List<Review>> getMerchantReviews(
    String merchantId, {
    int? limit,
    int? offset,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
