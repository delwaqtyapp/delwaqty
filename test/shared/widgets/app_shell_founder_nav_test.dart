import 'package:flutter/material.dart';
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
import 'package:delwaqty/shared/widgets/founder_bottom_nav.dart';

import '../../helpers/golden_harness.dart';

// End-to-end shell behaviour for the Founder bottom bar: the five
// destinations navigate for real (branches, chat push, side menu),
// the cart pill appears only with items and opens the cart, and the
// scroll glow follows a fling and settles at rest.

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
            // The real SupportChatModule registers this entry for every
            // app; the customer shell filter must drop it (chat is a
            // bottom-bar destination in the customer app now).
            DrawerEntry(
              id: 'support_chat',
              label: (ctx) => AppLocalizations.of(ctx).supportChat,
              icon: Icons.chat_bubble_outline_rounded,
              onTap: (ctx, ref) => ctx.push('/support'),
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
        GoRoute(path: '/support', builder: (c, s) => _stub('SUPPORT_STUB')),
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
        drawerEntryFilterProvider.overrideWithValue(
          (id) => id != 'support_chat',
        ),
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

  testWidgets('bar destinations switch branches', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.byType(FounderBottomNav), findsOneWidget);

    await tapKey(tester, 'founder-nav-search');
    expect(find.text('SEARCH_STUB'), findsOneWidget);

    await tapKey(tester, 'founder-nav-profile');
    expect(find.text('PROFILE_STUB'), findsOneWidget);

    await tapKey(tester, 'founder-nav-home');
    expect(find.text('row 0'), findsOneWidget);
  });

  testWidgets('chat opens support; guests go to login', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tapKey(tester, 'founder-nav-chat');
    expect(find.text('SUPPORT_STUB'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(buildApp(auth: const AuthState.guest()));
    await tester.pumpAndSettle();
    await tapKey(tester, 'founder-nav-chat');
    expect(find.text('LOGIN_STUB'), findsOneWidget);
  });

  testWidgets('menu opens the side menu with orders inside', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tapKey(tester, 'founder-nav-menu');
    expect(find.byType(GlassMenuPanel), findsOneWidget);
    // Orders left the bar but stay one tap away in the side menu.
    expect(find.text('Orders'), findsWidgets);
    // Chat moved to the bar: its side-menu entry is gone in the
    // customer shell.
    expect(find.text('Support Chat'), findsNothing);

    await tester.tap(find.text('Orders').last);
    await tester.pumpAndSettle();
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

  testWidgets('scroll glow rises on a fling and settles at rest', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    double glow() => tester
        .widget<FounderBottomNav>(find.byType(FounderBottomNav))
        .glowListenable
        .value;
    expect(glow(), 0);

    await tester.fling(find.byType(ListView), const Offset(0, -500), 2400);
    await tester.pump(const Duration(milliseconds: 50));
    expect(glow(), greaterThan(0));

    await tester.pumpAndSettle();
    expect(glow(), 0);
  });

  group('goldens', () {
    // The cart pill's visual state (UI review note on PR #1976: the
    // pill had widget coverage only, no golden). The frame shows the
    // pill floating above the black founder bar with the unread dot
    // on home, Arabic, light and dark.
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
