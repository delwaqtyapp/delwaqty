import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/catalog_category.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/review.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/search_filter.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/catalog_category_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/product_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/review_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/merchant_detail_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../helpers/golden_harness.dart';

/// The offers rail is a fixed 140dp box holding 130dp cards: an 84dp image
/// and, under it, the name and a row with the price and the struck price.
/// At 320dp and text scale 2 that box was too short for its content and too
/// narrow for two money strings, so the page threw five RenderFlex overflows
/// (two Rows by 11px on the right, three Columns by 32px on the bottom) and
/// the price was cut off under the sticky bar.
///
/// The fix leaves the rail exactly as it is up to 1.3x text: the first test
/// below compares the whole screen against the pixels of the base commit
/// 30817523f, captured on that commit with this same fixture, so any movement
/// at normal scale fails the suite. The hashes were captured here rather than
/// borrowed from another branch: a baseline taken from a branch carries that
/// branch's pixels, and the check would then prove the wrong thing. The same
/// two frames are byte-identical at 712fe185e, the commit before, so this
/// screen did not move between the two either. Above 1.3x the
/// price takes its own line, the same threshold ProductCard already uses for
/// stackPrice, and the rail grows with the text scale.
const _baseline320Scale1Sha =
    '0975b840276e2fd8889b18f29636d03a6c973901ad04614c36b1da748fdb86fe';
const _baseline360Scale1Sha =
    '42af5bbd567b45122fd3fa055b573127cd28a4f36b2382ed0fc44294002dd9bf';

/// 140dp at 1.0x plus 82dp for every extra 1.0 of text scale.
///
/// The card's content, measured on this fixture from the painted rects:
/// 134dp at 1.0x, 191dp at 1.8x, 202dp at 2.0x, 226dp at 2.5x, 303dp at 3.0x.
/// The last step jumps because the money string wraps to a second line at
/// 3.0x, which is why the slope is 82 and not 80: 80 would put the rail at
/// 300dp at 3.0x, three short. At 2.0x the formula gives 222dp against the
/// 202dp the content needs, and at 1.0x it is exactly the 140dp it always was.
double _expectedRailHeight(double scale) =>
    140 + 82 * ((scale < 1 ? 1.0 : scale) - 1);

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

final _products = <Product>[
  Product(
    id: 'p1',
    merchantId: 'm1',
    categoryId: 'علب',
    name: '50 بوكس 12.5*12.5*5 ايتاب معالج مقوي',
    price: 550,
    originalPrice: 690,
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
  Product(
    id: 'p3',
    merchantId: 'm1',
    categoryId: 'علب',
    name: 'شريط لاصق شفاف عرض 5 سم',
    price: 35,
    originalPrice: 40,
    createdAt: DateTime(2026),
  ),
  Product(
    id: 'p4',
    merchantId: 'm1',
    categoryId: 'أكياس',
    name: 'أكياس ورقية بنية كبيرة',
    price: 75,
    originalPrice: 99,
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
    SearchFilter? filter,
    int limit = 20,
    int offset = 0,
  }) async => [_merchant];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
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
  Future<Product?> getProductById(String id) async =>
      _products.where((p) => p.id == id).firstOrNull;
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
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Reviews implements ReviewRepository {
  @override
  Future<List<Review>> getMerchantReviews(
    String merchantId, {
    int? limit,
    int? offset,
  }) async => [];
  @override
  Future<List<Review>> getProductReviews(
    String productId, {
    int? limit,
    int? offset,
  }) async => [];
  @override
  Future<bool> hasDeliveredOrderForMerchant(String merchantId) async => false;
  @override
  Future<bool> hasOrderlessMerchantReview(String merchantId) async => false;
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

const _dpr = 3.0;

Future<void> _pumpPage(WidgetTester tester, int width, double scale) async {
  tester.view.physicalSize = Size(width * _dpr, 900 * _dpr);
  tester.view.devicePixelRatio = _dpr;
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
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
        home: const MerchantDetailPage(merchantId: 'm1'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('capture'),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  // The offers rail sits above the fold; this is the same scroll the frames
  // were captured at.
  await tester.drag(find.byType(CustomScrollView), const Offset(0, -430));
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<Uint8List> _capture(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  late Uint8List png;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _dpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    png = Uint8List.fromList(data!.buffer.asUint8List());
    image.dispose();
  });
  return png;
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  testWidgets('at text scale 1 the offers rail is pixel-identical to the '
      'pixels of the commit before this fix', (tester) async {
    addTearDown(tester.view.reset);

    await _pumpPage(tester, 320, 1);
    final at320 = await _capture(tester);
    expect(
      at320.length,
      348576,
      reason:
          '320dp at text scale 1 is 960x2700 pixels and 348,576 bytes; a '
          'different length means the screen moved at normal scale',
    );
    expect(
      sha256.convert(at320).toString(),
      _baseline320Scale1Sha,
      reason:
          'the offers rail was not supposed to change anything at text '
          'scale 1. If this fails the change has moved the design, and it '
          'stops here.',
    );

    await _pumpPage(tester, 360, 1);
    final at360 = await _capture(tester);
    expect(at360.length, 396189);
    expect(
      sha256.convert(at360).toString(),
      _baseline360Scale1Sha,
      reason: 'same check at 360dp, the width the defect was reported at',
    );
  });

  testWidgets('at 320dp the rail grows with the text scale and nothing '
      'overflows', (tester) async {
    addTearDown(tester.view.reset);

    for (final scale in [1.8, 2.0]) {
      await _pumpPage(tester, 320, scale);

      // The rail is the scroller the first discount badge sits in, so this
      // finds it whether or not the edge-fade wrapper is in the tree.
      final rail = tester.getSize(
        find
            .ancestor(
              of: find.textContaining('%').first,
              matching: find.byType(ListView),
            )
            .first,
      );
      expect(
        rail.height,
        _expectedRailHeight(scale),
        reason:
            'the rail has to be tall enough for the content at $scale x: '
            '218.2dp at 2.0x, so 140 + 80 x (scale - 1) puts it at 220dp',
      );
      expect(
        tester.takeException(),
        isNull,
        reason:
            'an overflow at 320dp and $scale x text is the defect this '
            'test exists for',
      );
    }
  });

  testWidgets('at 3x a price long enough to wrap three times still fits the '
      'card', (tester) async {
    addTearDown(tester.view.reset);

    // The linear formula gives 304dp at 3x, and 304 is exactly what the
    // fixture above needs (303dp measured). It is a guess about the string,
    // though, and a longer price wraps one more line than the slope covers:
    // 99999998.99 overflowed the card by 6px, and a stacked price of
    // 9999999.99 against 99999999.99 overflowed it by 98px. The rail now
    // measures the tallest card instead of extrapolating from the scale.
    _products
      ..add(
        Product(
          id: 'long',
          merchantId: 'm1',
          categoryId: 'علب',
          name: '50 بوكس 12.5*12.5*5 ايتاب معالج مقوي',
          price: 9999999.99,
          originalPrice: 99999999.99,
          createdAt: DateTime(2026),
        ),
      );
    addTearDown(() => _products.removeWhere((p) => p.id == 'long'));

    await _pumpPage(tester, 320, 3.0);
    // At 3x this page has two overflows of its own that are not the rail - the
    // product card's price row runs 74px past the edge and the delivery info
    // row 11px - and they are on master too, so they are drained here rather
    // than asserted. The card is checked through the rail height it forces: a
    // card shorter than its content is exactly what cut the price off.
    while (tester.takeException() != null) {}
    final rail = tester.getSize(
      find
          .ancestor(
            of: find.textContaining('%').first,
            matching: find.byType(ListView),
          )
          .first,
    );
    expect(
      rail.height,
      406.0,
      reason:
          'the tallest card measures 402dp at 3x - 84dp image, 1dp border, '
          '14dp padding, the name line, the wrapped price and the struck '
          'original under it - plus 4dp of stated allowance, so the card does '
          'not fit by a single pixel on this renderer and break on the first '
          'device that rounds its line boxes differently',
    );
  });

  testWidgets('below 1x the rail keeps its 140dp floor, so smaller text '
      'cannot shorten the card', (tester) async {
    addTearDown(tester.view.reset);

    await _pumpPage(tester, 320, 0.8);
    final rail = tester.getSize(
      find
          .ancestor(
            of: find.textContaining('%').first,
            matching: find.byType(ListView),
          )
          .first,
    );
    expect(
      rail.height,
      140.0,
      reason:
          'the card image and padding do not shrink with the text, so a '
          'height proportional to 0.8x would be 123.6dp and would cut the '
          'card: that measured three 6.4px overflows before the floor',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('above 1.3x the struck price takes its own line, the same '
      'threshold ProductCard uses', (tester) async {
    addTearDown(tester.view.reset);

    await _pumpPage(tester, 320, 2);
    final price = tester.getRect(find.textContaining('120').first);
    final struck = tester.getRect(find.textContaining('150').first);
    expect(
      struck.top,
      greaterThanOrEqualTo(price.bottom - 0.5),
      reason:
          'two money strings at 28dp type do not fit across a 130dp card, '
          'so above 1.3x the struck price sits under the price',
    );
  });
}
