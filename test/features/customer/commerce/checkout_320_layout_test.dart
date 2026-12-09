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

/// The checkout order summary on the phone this app is sold to: 320dp, 2x
/// text, both languages.
///
/// It used to end every label that did not fit with "..." ("المجموع الفرعي"
/// read "المجموع ال...", "وقت التوصيل المقدر" read "وقت..."). An ellipsis
/// overflows nothing, so no test failed and no striped band was drawn: it
/// just looked deliberate. The assertion is therefore not the absence of an
/// exception but `didExceedMaxLines == false` on each label, which is true
/// only when the words are all there.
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
    // Unreachable on purpose: the fee/ETA providers fail fast and the page
    // falls back to the cart's own numbers, the same way the existing
    // checkout tests stand up.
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
    // The summary card fades in behind an AnimatedFadeIn delay; a single
    // short pump leaves it at zero opacity and the labels are not laid out.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  for (final testCase in const [
    (
      'ar',
      ['المجموع الفرعي', 'رسوم التوصيل', 'وقت التوصيل المقدر', 'الإجمالي'],
    ),
    ('en', ['Subtotal', 'Delivery Fee', 'Estimated delivery', 'Total']),
  ]) {
    final locale = testCase.$1;
    final labels = testCase.$2;

    testWidgets('checkout 320-$locale-2x: no row overflows', (tester) async {
      await pumpCheckout(tester, locale);
      expect(tester.takeException(), isNull);
    });

    testWidgets('checkout 320-$locale-2x: no summary label is truncated', (
      tester,
    ) async {
      await pumpCheckout(tester, locale);
      for (final label in labels) {
        // The same words also label the totals bar at the foot of the page,
        // so every instance has to be whole, not just the first.
        final finder = find.text(label);
        expect(finder, findsWidgets, reason: '"$label" is not on the page');
        for (final element in finder.evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: '"$label" was cut short',
          );
          final rect = tester.getRect(
            find.byElementPredicate((e) => e == element),
          );
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(320));
        }
      }
    });
  }
}
