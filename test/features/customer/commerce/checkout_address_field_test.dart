// The delivery address field at 320dp with the 2x text scale the phone's
// accessibility setting actually runs at, and at 1x with a long address.
//
// The defect: a single-line TextField shows the END of text wider than
// itself. Nothing overflows, nothing throws, and the field looks fine - it
// paints "ة نصر، القاهرة" and the street, the building and the floor are
// simply not on screen. It is not a focus or caret problem: three fields with
// the caret at the start, the middle and the end paint identically, so moving
// the caret fixes nothing. The trigger is the address being wider than the
// field, at 1x as well as 2x.
//
// So the field opens two lines tall and grows to hold the whole address, and
// the assertion is geometric: the field's painted height must be at least the
// height the address needs at the field's own width. A single-line field
// fails that by five lines' worth at 2x.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState, User;

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../support/render_fonts.dart';

/// The break-it team's address, character for character.
const String kLongAddress =
    '١٢ شارع العقاد، عمارة ٧، الدور الثالث، شقة ٩، مدينة نصر، القاهرة';

class _MockMerchantRepository extends Mock implements MerchantRepository {}

class _FixedCart extends CartNotifier {
  _FixedCart(this.cart);
  final Cart cart;
  @override
  Future<List<Cart>> build() async => [cart];
}

class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _LongAddress extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30.0626,
    longitude: 31.2497,
    detailedAddress: kLongAddress,
  );
}

Cart _cart() => Cart(
  id: 'c1',
  merchantId: 'm1',
  merchantName: 'سوبر ماركت النور',
  items: const [
    CartItem(
      id: 'p1-item',
      productId: 'p1',
      productName: 'زيت عافية ذرة ١.٥ لتر',
      quantity: 2,
      unitPrice: 1255.5,
      totalPrice: 2511,
    ),
  ],
  subtotal: 2638.25,
  deliveryFee: 20,
  total: 2658.25,
  updatedAt: DateTime(2026, 12, 9),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadRenderFonts();
    final FontLoader cairo = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-400.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-600.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-700.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-800.ttf'));
    await cairo.load();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pumpCheckout(
    WidgetTester tester, {
    required double width,
    required double textScale,
  }) async {
    final MerchantRepository merchantRepo = _MockMerchantRepository();
    when(() => merchantRepo.getMerchantById(any()))
        .thenAnswer((_) async => null);

    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartProvider.overrideWith(() => _FixedCart(_cart())),
          merchantRepositoryProvider.overrideWithValue(merchantRepo),
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_LongAddress.new),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => null),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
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
    expect(tester.takeException(), isNull);
  }

  /// The height [kLongAddress] needs, laid out at [width] with the field's
  /// own style and text scale.
  double neededHeight(WidgetTester tester, RenderEditable editable) {
    final TextSpan span = editable.text! as TextSpan;
    final TextPainter painter = TextPainter(
      text: TextSpan(text: kLongAddress, style: span.style),
      textDirection: TextDirection.rtl,
      textScaler: MediaQuery.textScalerOf(
        tester.element(find.byType(CheckoutPage)),
      ),
    )..layout(maxWidth: editable.size.width);
    return painter.height;
  }

  for (final ({double width, double scale}) config
      in <({double width, double scale})>[
        (width: 320, scale: 2),
        (width: 360, scale: 1),
        (width: 360, scale: 2),
      ]) {
    testWidgets('address field puts both icons on the first line at '
        '${config.width.toInt()}dp with ${config.scale}x text', (
      WidgetTester tester,
    ) async {
      await pumpCheckout(tester, width: config.width, textScale: config.scale);

      final RenderEditable editable = tester
          .state<EditableTextState>(find.byType(EditableText).first)
          .renderEditable;
      final double bandTop = editable.localToGlobal(Offset.zero).dy;
      final double bandCentre = bandTop + editable.preferredLineHeight / 2;

      // The pin says "this is your address on a map" and the map button
      // opens it. Centred in a five-line field they sit beside the third
      // line and point at the middle of the address. Both belong to the
      // first line, which is the line the customer reads first.
      for (final IconData icon in <IconData>[
        Icons.location_on_outlined,
        Icons.map_rounded,
      ]) {
        final Rect painted = tester.getRect(find.byIcon(icon).first);
        final double centre = painted.center.dy;
        expect(
          centre,
          inInclusiveRange(bandTop, bandTop + editable.preferredLineHeight),
          reason:
              '$icon sits at $centre, outside the first line '
              '($bandTop to ${bandTop + editable.preferredLineHeight})',
        );
        expect(
          centre,
          closeTo(bandCentre, 2),
          reason: '$icon is not centred on the first line',
        );
      }
    });

    testWidgets(
      'address field holds the whole address at ${config.width.toInt()}dp '
      'with ${config.scale}x text',
      (WidgetTester tester) async {
        await pumpCheckout(
          tester,
          width: config.width,
          textScale: config.scale,
        );

        final EditableTextState state = tester.state<EditableTextState>(
          find.byType(EditableText).first,
        );
        final RenderEditable editable = state.renderEditable;
        expect((editable.text! as TextSpan).text, kLongAddress);

        final double needed = neededHeight(tester, editable);
        expect(
          editable.size.height,
          greaterThanOrEqualTo(needed - 1),
          reason:
              'the field is ${editable.size.height}dp tall and the address '
              'needs $needed at this width, so its last lines are off screen',
        );
        // And it is a taller field than one line, not a one-line field that
        // happens to hold this address.
        expect(
          editable.size.height,
          greaterThan(editable.preferredLineHeight * 1.8),
        );
      },
    );
  }
}
