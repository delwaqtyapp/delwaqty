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
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_floating_pill.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';
import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';

import '../../helpers/golden_harness.dart';

// End-to-end shell behaviour for the Founder glass bar: its four
// destinations navigate for real (two shell branches, two pushed routes),
// the cart pill appears only with items and opens the cart, and home's dot
// follows unread notifications. The black bar the founder cancelled on
// 17 Dec is gone, so nothing here looks for its keys.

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
    int unread = 0,
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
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
        unreadCountStreamProvider.overrideWith((_) => Stream.value(unread)),
      ],
      child: RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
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

  testWidgets('the bar is the glass bar, four destinations, home selected', (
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

  testWidgets('home dot follows unread notifications', (tester) async {
    await tester.pumpWidget(buildApp(unread: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('founder-nav-home-dot')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(buildApp(unread: 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('founder-nav-home-dot')), findsNothing);
  });

  group('goldens', () {
    // The cart pill's visual state (UI review note on PR #1976: the
    // pill had widget coverage only, no golden). The frame shows the
    // pill floating above the glass bar with the unread dot on home,
    // Arabic, light and dark.
    for (final dark in [false, true]) {
      final variant = dark ? 'dark' : 'light';
      testWidgets('cart pill golden ar $variant', (tester) async {
        setGoldenViewport(tester);
        await tester.pumpWidget(
          buildApp(
            carts: [_cartWithItems()],
            unread: 2,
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
        expect(
          find.byKey(const ValueKey('founder-nav-home-dot')),
          findsOneWidget,
        );
        await expectLater(
          find.byKey(const ValueKey('capture')),
          matchesGoldenFile('goldens/cart_pill_ar_$variant.png'),
        );
        await drainSystemFontsChange(tester);
      });
    }
  });
}
