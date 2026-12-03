import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cancel_order_button.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_conflict_guard.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/refund_request_section.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../../../helpers/golden_harness.dart';

final _order = Order(
  id: 'o1',
  merchantId: 'm1',
  merchantName: 'شومصر ShowMasr',
  subtotal: 550,
  total: 565,
  status: OrderStatus.delivered,
  paymentStatus: PaymentStatus.paid,
  createdAt: DateTime.now().subtract(const Duration(days: 1)),
);

final _pendingOrder = Order(
  id: 'o2',
  merchantId: 'm1',
  merchantName: 'شومصر ShowMasr',
  subtotal: 550,
  total: 565,
  status: OrderStatus.pending,
  createdAt: DateTime.now(),
);

final _cart = Cart(
  id: 'c1',
  merchantId: 'other',
  merchantName: 'متجر آخر',
  items: [
    const CartItem(
      id: 'i1',
      productId: 'p1',
      productName: 'علب كرتون',
      quantity: 1,
      unitPrice: 120,
    ),
  ],
  updatedAt: DateTime(2026),
);

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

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
      await precacheImage(
        const AssetImage('assets/egypt/genie/empty_cart.webp'),
        context,
      );
    });
    await tester.pump();
  }

  Widget background() => Scaffold(
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: const [
        SizedBox(height: 60),
        Text('السلة', textAlign: TextAlign.center),
        Card(child: ListTile(title: Text('علب كرتون للتغليف'))),
        Card(child: ListTile(title: Text('بوكس ايتاب مقوي'))),
      ],
    ),
  );

  final variants = <String, ({Locale locale, bool dark})>{
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  for (final e in variants.entries) {
    testWidgets('cart conflict glass dialog ${e.key}', (tester) async {
      WidgetRef? capturedRef;
      await pumpScene(
        tester,
        home: Consumer(
          builder: (context, ref, _) {
            capturedRef = ref;
            return background();
          },
        ),
        locale: e.value.locale,
        dark: e.value.dark,
        overrides: [currentCartProvider.overrideWithValue(_cart)],
      );
      final element = tester.element(find.byType(Scaffold));
      unawaited(
        confirmCartMerchantSwitch(
          context: element,
          ref: capturedRef!,
          merchantId: 'm1',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_cart_conflict_${e.key}.png'),
      );
    });

    testWidgets('cancel order glass dialog ${e.key}', (tester) async {
      await pumpScene(
        tester,
        home: Scaffold(
          body: Center(
            child: CancelOrderButton(order: _pendingOrder, onCancelled: () {}),
          ),
        ),
        locale: e.value.locale,
        dark: e.value.dark,
      );
      await tester.tap(find.byType(CancelOrderButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_cancel_order_${e.key}.png'),
      );
    });

    testWidgets('refund request glass dialog ${e.key}', (tester) async {
      await pumpScene(
        tester,
        home: Scaffold(
          body: Center(child: RefundRequestSection(order: _order)),
        ),
        locale: e.value.locale,
        dark: e.value.dark,
        overrides: [
          refundRequestForOrderProvider('o1').overrideWith((ref) async => null),
        ],
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byType(OutlinedButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/glass_refund_${e.key}.png'),
      );
    });
  }
}
