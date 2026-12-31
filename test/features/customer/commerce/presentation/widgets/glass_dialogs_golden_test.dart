import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/data/repositories/local_cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/cart_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cancel_order_button.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_conflict_guard.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/refund_request_section.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';

import '../../../../../helpers/golden_harness.dart';

// Money strings in this file follow the owner's rule of 17:21 and his choice
// of per amount over uniform decimals at 17:25: a whole amount prints with no
// decimal point, an amount with any fraction prints exactly two. The goldens
// were regenerated when the formatter stopped padding whole amounts.

final _merchant = Merchant(
  id: 'm1',
  name: 'شومصر ShowMasr',
  type: MerchantType.grocery,
  latitude: 30.1,
  longitude: 31.2,
  city: 'القاهرة',
  rating: 5,
  ratingCount: 0,
  estimatedDeliveryMinutes: 30,
  deliveryFee: 15,
  minimumOrder: 0,
  createdAt: DateTime(2026),
);

Order _order(OrderStatus status, PaymentStatus payment) => Order(
  id: 'o1',
  merchantId: 'm1',
  merchantName: 'شومصر ShowMasr',
  items: const [
    OrderItem(
      productId: 'p1',
      productName: 'علب كرتون للتغليف',
      quantity: 2,
      unitPrice: 120,
      totalPrice: 240,
    ),
  ],
  subtotal: 240,
  deliveryFee: 15,
  total: 255,
  status: status,
  paymentStatus: payment,
  createdAt: DateTime.now(),
);

class _Merchants implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => _merchant;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Orders implements OrderRepository {
  _Orders(this.order);
  final Order order;
  @override
  Future<Order?> getOrderById(String id) async => order;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  WidgetRef? capturedRef;

  Future<void> pumpScene(
    WidgetTester tester, {
    required Widget home,
    required Locale locale,
    required bool dark,
    List<Override> overrides = const [],
  }) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          darkTheme: AppTheme.darkTheme(fontFamily: 'Cairo'),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('capture'),
            child: child ?? const SizedBox.shrink(),
          ),
          home: home,
        ),
      ),
    );
    await tester.pump();
    // Precache the genie assets so goldens render them deterministically.
    await tester.runAsync(() async {
      final context = tester.element(find.byType(RepaintBoundary).first);
      for (final asset in [
        'assets/egypt/genie/scene_cart.webp',
        'assets/egypt/genie/scene_empty_state.webp',
        'assets/egypt/genie/scene_rate.webp',
        'assets/egypt/genie/scene_search_empty.webp',
      ]) {
        await precacheImage(AssetImage(asset), context);
      }
    });
    await tester.pump();
  }

  /// The real cart page with one item, ready for a dialog to open over it.
  Future<void> pumpCartPage(
    WidgetTester tester, {
    required Locale locale,
    required bool dark,
  }) async {
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'شومصر ShowMasr',
      item: const CartItem(
        id: 'i1',
        productId: 'p1',
        productName: 'علب كرتون للتغليف',
        quantity: 1,
        unitPrice: 120,
      ),
    );
    await pumpScene(
      tester,
      home: Consumer(
        builder: (context, ref, _) {
          capturedRef = ref;
          return const CartPage();
        },
      ),
      locale: locale,
      dark: dark,
      overrides: [
        cartRepositoryProvider.overrideWithValue(repo),
        merchantRepositoryProvider.overrideWithValue(_Merchants()),
        // No Supabase in goldens: pin the flag off so the guard resolves
        // deterministically to the two-option dialog.
        multiStoreCartEnabledProvider.overrideWith((_) async => false),
      ],
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  /// A loaded transfer context for the frames below.
  ///
  /// These two goldens pump the whole OrderTrackingPage, and that page embeds
  /// OrderTransferFlow. Without this override the flow's context read fails (no
  /// Supabase in a golden) and the frame ends up measuring that section's error
  /// styling as much as the dialog: a change to the failure block moved 70% of
  /// these pixels. A loaded context renders the legacy payments card, so the
  /// frame is about the dialog again.
  DirectPaymentsApi _loadedTransferContext() => DirectPaymentsApi(
    userId: () => 'u1',
    call: (name, params) async => {
      'ok': true,
      'direct': false,
      'methods': <Map<String, dynamic>>[],
    },
  );

  final variants = <String, ({Locale locale, bool dark})>{
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  for (final e in variants.entries) {
    testWidgets('cart conflict glass dialog ${e.key}', (tester) async {
      await pumpCartPage(tester, locale: e.value.locale, dark: e.value.dark);
      final element = tester.element(find.byType(CartPage));
      unawaited(
        confirmCartMerchantSwitch(
          context: element,
          ref: capturedRef!,
          merchantId: 'm2',
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        if (find.byType(GlassDialog).evaluate().isNotEmpty) break;
      }
      // Finish the dialog entrance animation before the capture.
      await tester.pump(const Duration(seconds: 1));
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_cart_conflict_${e.key}.png'),
      );
    });

    testWidgets('clear cart glass dialog ${e.key}', (tester) async {
      await pumpCartPage(tester, locale: e.value.locale, dark: e.value.dark);
      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_clear_cart_${e.key}.png'),
      );
    });

    testWidgets('cancel order glass dialog ${e.key}', (tester) async {
      await pumpScene(
        tester,
        home: const OrderTrackingPage(orderId: 'o1'),
        locale: e.value.locale,
        dark: e.value.dark,
        overrides: [
          orderRepositoryProvider.overrideWithValue(
            _Orders(_order(OrderStatus.pending, PaymentStatus.unpaid)),
          ),
          orderDeliveryRideProvider('o1')
              .overrideWith((ref) => Stream.value(null)),
          directPaymentsApiProvider.overrideWithValue(_loadedTransferContext()),
        ],
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      // The button sits below the 390x844 viewport after the tracking
      // reorder (ETA + map on top) and the ListView builds lazily, so it
      // is not built until the list is scrolled to it. Scroll first;
      // the button itself exists and the screen is not touched.
      await tester.scrollUntilVisible(find.byType(CancelOrderButton), 200);
      await tester.pump();
      await tester.tap(find.byType(CancelOrderButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_cancel_order_${e.key}.png'),
      );
    });

    testWidgets('refund request glass dialog ${e.key}', (tester) async {
      await pumpScene(
        tester,
        home: const OrderTrackingPage(orderId: 'o1'),
        locale: e.value.locale,
        dark: e.value.dark,
        overrides: [
          orderRepositoryProvider.overrideWithValue(
            _Orders(_order(OrderStatus.delivered, PaymentStatus.paid)),
          ),
          orderDeliveryRideProvider('o1')
              .overrideWith((ref) => Stream.value(null)),
          refundRequestForOrderProvider('o1').overrideWith((ref) async => null),
          directPaymentsApiProvider.overrideWithValue(_loadedTransferContext()),
        ],
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      // Same lazy-ListView reason as the cancel button above: the
      // section is below the fold until the list is scrolled to it.
      await tester.scrollUntilVisible(find.byType(RefundRequestSection), 200);
      await tester.pump();
      await tester.tap(find.byType(RefundRequestSection));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_refund_${e.key}.png'),
      );
    });

    testWidgets('avatar picker glass dialog ${e.key}', (tester) async {
      await pumpCartPage(tester, locale: e.value.locale, dark: e.value.dark);
      // Mirrors the pickAndUploadAvatar source dialog.
      showDialog<void>(
        context: tester.element(find.byType(CartPage)),
        barrierColor: kGlassBarrierColor,
        builder: (dialogContext) {
          final l10n = AppLocalizations.of(dialogContext);
          return GlassDialog(
            genieAsset: GenieKind.gallery.path,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: Text(l10n.chooseFromGallery),
                  onTap: () => Navigator.of(dialogContext).pop(),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: Text(l10n.takePhoto),
                  onTap: () => Navigator.of(dialogContext).pop(),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.cancel),
              ),
            ],
          );
        },
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_avatar_picker_${e.key}.png'),
      );
    });

    testWidgets('review eligibility glass dialog ${e.key}', (tester) async {
      await pumpCartPage(tester, locale: e.value.locale, dark: e.value.dark);
      // Mirrors the restaurant/service review eligibility dialog.
      showDialog<void>(
        context: tester.element(find.byType(CartPage)),
        barrierColor: kGlassBarrierColor,
        builder: (dialogContext) {
          final l10n = AppLocalizations.of(dialogContext);
          return GlassDialog(
            genieAsset: GenieKind.merchantReviews.path,
            content: Text(l10n.serviceReviewNeedsCompletedBooking),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.ok),
              ),
            ],
          );
        },
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_review_info_${e.key}.png'),
      );
    });
  }
}
