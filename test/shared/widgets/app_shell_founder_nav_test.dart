import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/core/module/shell_customization.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_floating_pill.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';
import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';

import '../../helpers/golden_harness.dart';

// End-to-end shell behaviour for the Founder floating icon row: its four
// destinations navigate for real (two shell branches, two pushed routes) and
// the cart pill appears only with items and opens the cart. The black bar the
// founder cancelled on 17 Dec is gone, so nothing here looks for its keys.
// The only dot the bar knows is the orders one, and it comes through
// founderNavOrdersDotProvider - off unless something fills the slot, which is
// what the customer app does with the live orders source.

class _FakeAuthNotifier extends AuthStateNotifier {
  _FakeAuthNotifier(this._state);

  final AuthState _state;

  @override
  AuthState build() => _state;
}

class _FakeCartNotifier extends CartNotifier {
  _FakeCartNotifier(this._carts);

  final List<Cart> _carts;

  @override
  Future<List<Cart>> build() async => _carts;
}

class _Tab extends FeatureModule {
  _Tab(this._id, this._path, this._priority, this._page, {this.entries});

  final String _id;
  final String _path;
  final int _priority;
  final Widget _page;
  final List<DrawerEntry>? entries;

  @override
  String get id => _id;

  @override
  String name(BuildContext context) => _id;

  @override
  IconData? get icon => Icons.circle;

  @override
  bool get isNavModule => true;

  @override
  int get navPriority => _priority;

  @override
  List<DrawerEntry> get drawerEntries => entries ?? const [];

  @override
  StatefulShellBranch? buildBranch() => StatefulShellBranch(
    routes: [GoRoute(path: _path, builder: (c, s) => _page)],
  );
}

Widget _stub(String label) => Scaffold(body: Center(child: Text(label)));

Widget _homeList() => Scaffold(
  body: ListView.builder(
    itemCount: 100,
    itemBuilder: (context, i) => SizedBox(height: 60, child: Text('row $i')),
  ),
);

Cart _cartWithItems() => Cart(
  id: 'c1',
  merchantId: 'm1',
  merchantName: 'Shop',
  items: const [
    CartItem(
      id: 'i1',
      productId: 'p1',
      productName: 'Milk',
      quantity: 2,
      unitPrice: 50,
    ),
  ],
  subtotal: 100,
  total: 115,
  updatedAt: DateTime(2026, 12, 17),
);

/// The bar's destinations, by the ids the bar keys them with.
const _destinations = ['home', 'cart', 'orders', 'profile'];

void main() {
  late SharedPreferencesService prefsService;

  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
    FeatureRegistry.instance
      ..registerAll([
        _Tab(
          'home',
          '/home',
          10,
          _homeList(),
          entries: [
            DrawerEntry(
              id: 'orders',
              label: (ctx) => AppLocalizations.of(ctx).orders,
              icon: Icons.receipt_long_outlined,
              onTap: (ctx, ref) => ctx.go('/orders'),
            ),
          ],
        ),
        _Tab('search', '/search', 20, _stub('SEARCH_STUB')),
        _Tab('profile', '/profile', 40, _stub('PROFILE_STUB')),
      ])
      ..freeze();
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefsService = SharedPreferencesService(
      await SharedPreferences.getInstance(),
    );
  });

  Widget buildApp({
    AuthState auth = const AuthState.unauthenticated(),
    List<Cart> carts = const [],
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
    double textScale = 1.0,
    bool ordersDot = false,
  }) {
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        FeatureRegistry.instance.buildShellRoute(),
        GoRoute(path: '/login', builder: (c, s) => _stub('LOGIN_STUB')),
        GoRoute(path: '/orders', builder: (c, s) => _stub('ORDERS_STUB')),
        GoRoute(path: '/market/cart', builder: (c, s) => _stub('CART_STUB')),
      ],
    );
    return ProviderScope(
      overrides: [
        authStateProvider.overrideWith(() => _FakeAuthNotifier(auth)),
        sharedPreferencesProvider.overrideWithValue(prefsService),
        shellBottomNavStyleProvider.overrideWithValue(
          ShellBottomNavStyle.founder,
        ),
        shellFloatingPillProvider.overrideWithValue(const CartFloatingPill()),
        cartProvider.overrideWith(() => _FakeCartNotifier(carts)),
        founderNavOrdersDotProvider.overrideWithValue(ordersDot),
      ],
      child: RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          theme: ThemeData(
            fontFamily: 'Cairo',
            brightness: brightness,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF5B3DF0),
              brightness: brightness,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('the floating icon row has four destinations, home selected', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byType(FounderGlassNav), findsOneWidget);
    for (final id in _destinations) {
      expect(
        find.byKey(ValueKey('founder-nav-$id')),
        findsOneWidget,
        reason: id,
      );
    }
    // The bar the founder cancelled is gone: no search, chat or menu
    // destination, and no dot on orders until something says what it counts.
    for (final gone in ['search', 'chat', 'menu', 'orders-dot']) {
      expect(
        find.byKey(ValueKey('founder-nav-$gone')),
        findsNothing,
        reason: gone,
      );
    }
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('founder-nav-home')))
          .hasFlag(SemanticsFlag.isSelected),
      isTrue,
      reason: 'home is the open branch, so home is the solid icon',
    );
    semantics.dispose();
  });

  testWidgets('destinations switch branches', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tapKey(tester, 'founder-nav-profile');
    expect(find.text('PROFILE_STUB'), findsOneWidget);

    await tapKey(tester, 'founder-nav-home');
    expect(find.text('row 0'), findsOneWidget);
  });

  testWidgets('cart and orders open their routes', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tapKey(tester, 'founder-nav-cart');
    expect(find.text('CART_STUB'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tapKey(tester, 'founder-nav-orders');
    expect(find.text('ORDERS_STUB'), findsOneWidget);
  });

  testWidgets('cart pill hides empty, shows count and total, opens cart', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cart-floating-pill')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(buildApp(carts: [_cartWithItems()]));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cart-floating-pill')), findsOneWidget);
    expect(find.textContaining('115'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cart-floating-pill')));
    await tester.pumpAndSettle();
    expect(find.text('CART_STUB'), findsOneWidget);
  });

  group('goldens', () {
    for (final dark in [false, true]) {
      final variant = dark ? 'dark' : 'light';
      testWidgets('customer nav at 320x568, 2x text, Arabic $variant', (
        tester,
      ) async {
        setGoldenViewport(tester, size: const Size(320, 568));
        await tester.pumpWidget(
          buildApp(
            carts: [_cartWithItems()],
            locale: const Locale('ar'),
            brightness: dark ? Brightness.dark : Brightness.light,
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        final navWidget = find.byType(FounderGlassNav);
        final nav = tester.getRect(navWidget);
        final shellScaffold = find
            .ancestor(of: navWidget, matching: find.byType(Scaffold))
            .first;
        expect(tester.widget<Scaffold>(shellScaffold).extendBody, isTrue);
        final pill = tester.getRect(
          find.byKey(const ValueKey('cart-floating-pill')),
        );
        expect(nav.height, 64);
        expect(nav.top - pill.bottom, 12);
        final shellBody = tester.getRect(find.byType(StatefulNavigationShell));
        expect(shellBody.bottom, greaterThan(nav.top));
        for (final id in _destinations) {
          final destination = find.byKey(ValueKey('founder-nav-$id'));
          expect(destination, findsOneWidget);
          final icon = find
              .descendant(of: destination, matching: find.byType(Icon))
              .first;
          final iconRect = tester.getRect(icon);
          expect(iconRect.top, greaterThanOrEqualTo(0), reason: id);
          expect(iconRect.bottom, lessThanOrEqualTo(568), reason: id);
        }
        // The selected glyph is painted in four layers (wide glow, tight glow,
        // reverse-tone ring, glyph), so the icon count is scoped to the
        // destination.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('founder-nav-home')),
            matching: find.byIcon(Icons.home_rounded),
          ),
          findsNWidgets(4),
        );
        expect(find.textContaining('115'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('row 99'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.text('row 99')).bottom,
          lessThanOrEqualTo(pill.top),
        );
        // The bar's one painted surface is the feathered band, and it sits
        // inside the SafeArea with the glyphs.
        expect(
          find.descendant(
            of: find.byType(FounderGlassNav),
            matching: find.byType(BackdropFilter),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await expectGoldenMatches(
          tester,
          find.byKey(const ValueKey('capture')),
          'goldens/customer_nav_320_scale20_ar_$variant.png',
        );
        await drainSystemFontsChange(tester);
      });
    }

    // The cart pill's visual state (UI review note on PR #1976: the
    // pill had widget coverage only, no golden). These widget goldens run
    // with shadows disabled: Flutter draws a hard outline where a device
    // draws the Material shadow, so on-device softness is unverified here.
    // The pill floats above the transparent icon row, Arabic, light and dark.
    for (final dark in [false, true]) {
      final variant = dark ? 'dark' : 'light';
      testWidgets('cart pill golden ar $variant', (tester) async {
        setGoldenViewport(tester);
        await tester.pumpWidget(
          buildApp(
            carts: [_cartWithItems()],
            locale: const Locale('ar'),
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('cart-floating-pill')),
          findsOneWidget,
        );
        expect(find.textContaining('115'), findsOneWidget);
        await expectGoldenMatches(
          tester,
          find.byKey(const ValueKey('capture')),
          'goldens/cart_pill_ar_$variant.png',
        );
        await drainSystemFontsChange(tester);
      });
    }
  });

  testWidgets('the orders dot appears when the orders source fills the slot', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp(ordersDot: true));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('founder-nav-orders-dot')),
      findsOneWidget,
      reason: 'an active order is the only thing the dot means',
    );
    // One dot, on orders: the other three destinations stay clean.
    for (final id in ['home', 'cart', 'profile']) {
      expect(
        find.byKey(ValueKey('founder-nav-$id-dot')),
        findsNothing,
        reason: id,
      );
    }
  });

  testWidgets('the dot does not survive as decoration with nothing to count', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('founder-nav-orders-dot')),
      findsNothing,
      reason: 'the slot defaults off, so no screen shows a dot it cannot clear',
    );
  });

  testWidgets('the dot does not take the tap away from orders', (tester) async {
    await tester.pumpWidget(buildApp(ordersDot: true));
    await tester.pumpAndSettle();

    await tapKey(tester, 'founder-nav-orders');

    expect(find.text('ORDERS_STUB'), findsOneWidget);
  });
}
