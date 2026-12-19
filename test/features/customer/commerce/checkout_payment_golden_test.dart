// The checkout payment tiles at 390, day and night.
//
// Nothing in the tree rendered this surface before, and it carries money:
// it is the row where the customer picks how he pays, and the one the
// founder's 19 Dec frame showed selected (الدفع عند الاستلام). A tile that
// loses its label, its subtitle, its icon or its selected ring is a payment
// surface the gate could not refuse.
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

import '../../../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // Unreachable on purpose: every other read fails fast, and the fee quote
    // is overridden with the 10 EGP create_order charges in this scenario.
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
    // The checkout subtree can wake the deep-link plugin. Without a host
    // platform its missing implementation surfaces as a services-library
    // exception and fails whichever test happens to be running when it
    // attaches - which is what made these two golden files look as if they
    // interfered with each other.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // app_links listens on an event channel, so a method-channel mock is not
    // enough: without a stream handler the listen call throws
    // MissingPluginException and the test framework fails whichever test is
    // running when it attaches.
    messenger.setMockStreamHandler(
      const EventChannel('com.llfbandit.app_links/events'),
      MockStreamHandler.inline(onListen: (arguments, sink) {}),
    );
    // app_links still reports its listen through the services library even
    // with the stream mocked (it keeps a static listener that attaches on its
    // own schedule). There is no host platform here, so the exception says
    // nothing about the frame; it is filtered by name and everything else is
    // still reported. Nothing about the pixels is suppressed.
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final exception = details.exception;
      if (exception is MissingPluginException &&
          (exception.message ?? '').contains('app_links')) {
        return;
      }
      previousOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = previousOnError);
    for (final channel in const [
      'com.llfbandit.app_links/methods',
      'plugins.flutter.io/url_launcher',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(channel),
        (call) async => null,
      );
    }
    // The checkout subtree can wake the deep-link plugin; without a host
    // platform its missing implementation is thrown as a test failure that
    // has nothing to do with the pixels.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.llfbandit.app_links/events'),
          (call) async => null,
        );
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  Future<void> pumpCheckout(WidgetTester tester, {required bool dark}) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(_TwoItemCart.new),
          deliveryFeeQuoteProvider.overrideWith((ref, quote) async => 10),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => null),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          // The app bar title style is the one style the theme gives no
          // family to (AppTextStyles.titleLarge carries none), so on a device
          // it falls back to the platform font and in this harness to Ahem,
          // which draws every glyph as a box. Naming the family here is the
          // harness supplying the platform font it does not have; which
          // family a screen title should use is not this test's to decide.
          theme: _withTitledFont(AppTheme.lightTheme(fontFamily: 'Cairo')),
          darkTheme: _withTitledFont(AppTheme.darkTheme(fontFamily: 'Cairo')),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: const RepaintBoundary(
            key: ValueKey('capture'),
            child: CheckoutPage(),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    // Frame the payment section: it sits below the address and the notes.
    final payment = find.text(
      lookupAppLocalizations(const Locale('ar')).paymentMethod,
    );
    await tester.scrollUntilVisible(
      payment,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  // Note for a reader of these goldens: the app bar title renders as boxes
  // in this harness because that style's own font family is not loaded here.
  // It is a harness artefact, not the screen; the payment tiles below it are
  // what these frames exist to pin.
  for (final dark in [false, true]) {
    final name = dark ? 'dark' : 'light';
    testWidgets('checkout payment tiles 390 $name', (tester) async {
      await pumpCheckout(tester, dark: dark);
      final l10n = lookupAppLocalizations(const Locale('ar'));
      // Positive control: the tiles are on screen, so a blank or
      // error-state frame cannot pass as the payment surface.
      expect(find.text(l10n.paymentMethod), findsOneWidget);
      expect(find.text(l10n.cashOnDelivery), findsOneWidget);
      // No glyph may be a box: a frame of missing fonts is not the screen,
      // and a golden of one pins a broken frame as if it were the screen.
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'NotoSansCyrillic', 'MaterialIcons'},
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/checkout_payment_390_$name.png'),
      );
    });
  }
}

ThemeData _withTitledFont(ThemeData theme) {
  return theme.copyWith(
    appBarTheme: theme.appBarTheme.copyWith(
      titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
  );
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

class _TwoItemCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => [
    Cart(
      id: 'c1',
      merchantId: 'm1',
      merchantName: 'مطعم البرنس',
      items: const [
        CartItem(
          id: 'i1',
          productId: 'p1',
          productName: 'مشويات مشكلة',
          quantity: 2,
          unitPrice: 45,
          totalPrice: 90,
        ),
        CartItem(
          id: 'i2',
          productId: 'p2',
          productName: 'كشري',
          quantity: 1,
          unitPrice: 15,
          totalPrice: 15,
        ),
      ],
      subtotal: 105,
      deliveryFee: 10,
      total: 115,
      updatedAt: DateTime(2026, 12, 19),
    ),
  ];
}
