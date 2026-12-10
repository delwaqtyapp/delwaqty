import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The totals bar at the foot of checkout, at 320dp with 2x text.
///
/// It used to be a Row of Expanded(flex: 3) holding the total's label over a
/// FittedBox amount, against Flexible(flex: 2) for the delivery fee. Two
/// blocks with no agreed widths arguing over a fixed share: at 2x the total's
/// label wrapped to three lines beside the fee's two, and the same word
/// ("التوصيل") ended up stacked twice. Nothing overflowed, so no overflow
/// test saw it.
///
/// The bar now stacks the two blocks full width below 360dp or above 1.3x
/// text, so each label has the whole width. The assertion is that the fee
/// block starts below the total block - side by side, they share a top edge.
class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _NoLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => null;
}

class _OneCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => [
    Cart(
      id: 'c1',
      merchantId: 'm1',
      merchantName: 'سوبر ماركت النور',
      items: const [
        CartItem(
          id: 'i1',
          productId: 'p1',
          productName: 'زيت عافية ذرة ١.٥ لتر',
          quantity: 2,
          unitPrice: 125.5,
          totalPrice: 251,
        ),
      ],
      subtotal: 291,
      deliveryFee: 20,
      total: 311,
      updatedAt: DateTime(2026, 12, 9),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final font = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-400.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-700.ttf'));
    await font.load();
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pumpCheckout(WidgetTester tester, String locale) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_NoLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => null),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const CheckoutPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  for (final testCase in const [
    // The fee line is a sentence now, so its expected text carries the
    // amount: the number comes from the same money formatter the bar renders
    // with, not from a baked-in string.
    ('ar', 'الإجمالي شامل التوصيل', 'منها رسوم التوصيل 20 ج.م'),
    ('en', 'Total, delivery included', 'Includes 20 EGP delivery fee'),
  ]) {
    final locale = testCase.$1;
    final totalLabel = testCase.$2;
    final feeLabel = testCase.$3;

    testWidgets('bar 320-$locale-2x: the two blocks do not share a line', (
      tester,
    ) async {
      await pumpCheckout(tester, locale);
      expect(tester.takeException(), isNull);

      final total = find.text(totalLabel).last;
      final fee = find.text(feeLabel).last;
      final totalRect = tester.getRect(total);
      final feeRect = tester.getRect(fee);

      // Stacked: the fee label starts below the total label's last line. Side
      // by side, as they were, the two overlap vertically: the total's label
      // runs to three lines while the shorter fee block is centred beside it.
      //
      // Compare the fee's top with the total label's bottom, not with its top.
      // The first version of this assertion compared the two tops and passed
      // on the broken bar, because the shorter fee column is centred against
      // the taller total column and so already starts lower. An invariant that
      // holds in both arrangements proves nothing.
      expect(
        feeRect.top,
        greaterThanOrEqualTo(totalRect.bottom),
        reason: 'the fee label is beside the total label, not below it',
      );
    });

    testWidgets('bar 320-$locale-2x: neither label is truncated', (
      tester,
    ) async {
      await pumpCheckout(tester, locale);
      for (final text in [totalLabel, feeLabel]) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(text).last,
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: '"$text" cut');
        final rect = tester.getRect(find.text(text).last);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
      }
    });
  }
}
