import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Founder correction 2026-12-12: the platform never asks the customer to
/// declare a tip — a tip is cash hand-to-hand outside the platform. The
/// rendered checkout must therefore carry no tip element in either
/// language. Each case first proves the summary really rendered (the total
/// is on screen), so "no tip found" cannot pass on a blank page.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // Unreachable on purpose: every other provider fails fast, and the
    // fee quote is overridden with the 10 EGP create_order charges in
    // this scenario (same harness as checkout_multi_store_summary_test).
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pumpCheckout(WidgetTester tester, Locale locale) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(_OneCart.new),
          deliveryFeeQuoteProvider.overrideWith((ref, quote) async => 10),
          multiStoreCartEnabledProvider.overrideWith((_) async => true),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => null),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: const CheckoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('english checkout renders no Tip element', (tester) async {
    await pumpCheckout(tester, const Locale('en'));
    expect(
      find.text('110 EGP'),
      findsWidgets,
      reason: 'positive control: checkout summary did not render',
    );
    expect(find.text('Tip'), findsNothing);
    expect(find.textContaining('tip'), findsNothing);
  });

  testWidgets('arabic checkout renders no tip element', (tester) async {
    await pumpCheckout(tester, const Locale('ar'));
    // Positive control: digits are Latin in both languages (money_format),
    // so the rendered total carries '110' whatever the currency suffix.
    expect(
      find.textContaining('110'),
      findsWidgets,
      reason: 'positive control: checkout summary did not render',
    );
    expect(find.text('إكرامية'), findsNothing);
    expect(find.textContaining('إكرامية'), findsNothing);
  });
}

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30.0,
    longitude: 31.0,
    detailedAddress: '1 Test St',
  );
}

class _OneCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => [
    Cart(
      id: 'c1',
      merchantId: 'm1',
      merchantName: 'Store One',
      items: const [
        CartItem(
          id: 'i1',
          productId: 'p1',
          productName: 'Item',
          quantity: 1,
          unitPrice: 100,
          totalPrice: 100,
        ),
      ],
      subtotal: 100,
      deliveryFee: 10,
      total: 110,
      updatedAt: DateTime(2026, 12, 3),
    ),
  ];
}
