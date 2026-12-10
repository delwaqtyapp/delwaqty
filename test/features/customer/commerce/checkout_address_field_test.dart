import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

/// The address the break-it run photographed. It does not fit a 320dp field
/// at 1x, which is the whole point.
const String kLongAddress =
    'شارع عباس العقاد، مدينة نصر، القاهرة، الدور الرابع شقة ١٢';

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _LongAddress extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async =>
      const UserLocation(latitude: 30.0, longitude: 31.0, detailedAddress: kLongAddress);
}

class _OneCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => <Cart>[
    Cart(
      id: 'c1',
      merchantId: 'm1',
      merchantName: 'Store One',
      items: const <CartItem>[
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
      updatedAt: DateTime(2026, 12, 7),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pumpCheckout(WidgetTester tester, {double scale = 1.0}) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_LongAddress.new),
          cartProvider.overrideWith(_OneCart.new),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => null),
          cartMerchantMinOrderProvider.overrideWith(
            (Ref ref, String id) async => null,
          ),
          cartMerchantDeliveryMinutesProvider.overrideWith(
            (Ref ref, String id) async => 35,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ar'),
          home: Builder(
            builder: (BuildContext ctx) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: TextScaler.linear(scale),
              ),
              child: const CheckoutPage(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The address field's own scroll offset: zero means the field is showing
  /// the start of the address, which is the street. A single-line field that
  /// cannot fit its value keeps this at the end, so the customer reads the
  /// city and the door number they are about to confirm is never on screen.
  RenderEditable addressField(WidgetTester tester) {
    return tester.allRenderObjects
        .whereType<RenderEditable>()
        .firstWhere(
          (RenderEditable r) =>
              (r.text?.toPlainText() ?? '').contains('عباس العقاد'),
        );
  }

  /// The address's first and last characters must both sit inside the
  /// field's own box. A field that scrolls to the tail of a long value puts
  /// the first characters outside it, which is the defect: the customer
  /// confirming the order reads the city and never sees the street.
  void expectAddressShownEndToEnd(RenderEditable re, {required bool wrapped}) {
    final List<TextBox> boxes = re.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: kLongAddress.length),
    );
    expect(boxes, isNotEmpty);
    for (final TextBox b in <TextBox>[boxes.first, boxes.last]) {
      expect(
        b.left,
        greaterThanOrEqualTo(-0.5),
        reason: 'an end of the address is off the start of the field',
      );
      expect(
        b.right,
        lessThanOrEqualTo(re.size.width + 0.5),
        reason: 'an end of the address is off the end of the field',
      );
      expect(
        b.top,
        greaterThanOrEqualTo(-0.5),
        reason: 'an end of the address is scrolled above the field',
      );
      expect(
        b.bottom,
        lessThanOrEqualTo(re.size.height + 0.5),
        reason: 'an end of the address is scrolled below the field',
      );
    }
    if (wrapped) {
      // Two lines or more: the field grew to fit the address instead of
      // scrolling inside a single line.
      expect(
        boxes.last.top,
        greaterThan(boxes.first.top),
        reason: 'the address must wrap, not scroll sideways',
      );
    }
  }

  testWidgets('the address shows from its start at 1x', (
    WidgetTester tester,
  ) async {
    await pumpCheckout(tester);
    expectAddressShownEndToEnd(addressField(tester), wrapped: true);
  });

  testWidgets('the address shows from its start at 2x', (
    WidgetTester tester,
  ) async {
    await pumpCheckout(tester, scale: 2);
    expectAddressShownEndToEnd(addressField(tester), wrapped: true);
  });
}
