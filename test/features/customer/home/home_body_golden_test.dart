import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/data/repositories/cached_service_booking_repository.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/campaigns/domain/entities/campaign.dart';
import 'package:delwaqty/features/_shared/campaigns/presentation/campaign_providers.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/nearby_merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/search_filter.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/favorite_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/commerce_discovery_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_floating_pill.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/premium_merchant_card.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/pages/home_page.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/module/shell_customization.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';
import 'package:delwaqty/shared/widgets/founder_glass_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/golden_harness.dart';
import '../home_services/helpers/service_samples.dart';

// Goldens for the Founder-approved main screen (2026-12-11 16:58 EET,
// UI HOLD on PR #1835): the home body with the search panel CLOSED --
// hero melt, genie logo centre-top, headline, category tiles with the
// label under the icon, «اكتشف الأفضل» premium tabs, premium cards and
// the floating customer icon row -- plus the restaurants/discovery list
// with the same tabs and horizontal premium cards. Arabic, light and
// dark, 390x844. The drawer and the search button/panel are untouched
// by these frames: the panel is never opened.
//
// Merchant photos come from a mocked HttpClient serving the pizza
// fixture for the fake CDN host only; every other host answers 404, so
// category tiles take their real icon fallback (label under icon, as
// in the approved image) instead of a stock photo. No RPC fires:
// every provider the two screens read is overridden.

const _imageUrl = 'https://cdn.delwaqty.test/merchant.png';

Cart _goldenCart() => Cart(
  id: 'golden-cart',
  merchantId: 'golden-shop',
  merchantName: 'Shop',
  items: const [
    CartItem(
      id: 'golden-item',
      productId: 'golden-product',
      productName: 'Milk',
      quantity: 1,
      unitPrice: 115,
    ),
  ],
  subtotal: 115,
  total: 115,
  updatedAt: DateTime(2026, 12, 17),
);

Uint8List _pizzaBytes() =>
    File('test/features/customer/home/fixtures/pizza.png').readAsBytesSync();

class _FakeHttpClient extends Fake implements HttpClient {
  _FakeHttpClient(this.bytes);

  final Uint8List bytes;

  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FakeRequest(bytes, ok: url.host == 'cdn.delwaqty.test');

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeRequest(bytes, ok: url.host == 'cdn.delwaqty.test');
}

class _FakeRequest extends Fake implements HttpClientRequest {
  _FakeRequest(this.bytes, {required this.ok});

  final Uint8List bytes;
  final bool ok;

  @override
  Future<HttpClientResponse> close() async => _FakeResponse(bytes, ok: ok);
}

class _FakeResponse extends Fake implements HttpClientResponse {
  _FakeResponse(this.bytes, {required this.ok});

  final Uint8List bytes;
  final bool ok;

  @override
  int get statusCode => ok ? 200 : 404;

  @override
  int get contentLength => ok ? bytes.length : 0;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(ok ? bytes : const <int>[])
      .listen(onData, onError: onError, onDone: onDone, cancelOnError: false);
}

class _FakeHttpOverrides extends HttpOverrides {
  _FakeHttpOverrides(this.bytes);

  final Uint8List bytes;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _FakeHttpClient(bytes);
}

class _GuestAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

class _FakeLocationNotifier extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => null;
}

class _MockCachedServiceRepo extends Mock
    implements CachedServiceBookingRepository {}

class _FakeFavoriteRepository implements FavoriteRepository {
  @override
  Future<List<Favorite>> getFavorites({FavoriteType? type}) async => const [];

  @override
  Future<bool> isFavorite(String targetId, FavoriteType type) async => false;

  @override
  Future<void> toggleFavorite({
    required String targetId,
    required FavoriteType type,
  }) async {}
}

Merchant _merchant(
  String id,
  String name, {
  double rating = 4.8,
  int ratingCount = 340,
  bool isFeatured = false,
  bool isVerified = false,
  int minutes = 15,
  double fee = 20,
}) => Merchant(
  id: id,
  name: name,
  type: MerchantType.restaurant,
  latitude: 30.04,
  longitude: 31.24,
  rating: rating,
  ratingCount: ratingCount,
  imageUrl: _imageUrl,
  isOpenNow: true,
  isFeatured: isFeatured,
  isVerified: isVerified,
  deliveryAvailable: true,
  estimatedDeliveryMinutes: minutes,
  deliveryFee: fee,
  city: 'القاهرة',
  createdAt: DateTime(2024),
);

final _merchants = <Merchant>[
  _merchant('m1', 'كشري أبو طارق', isFeatured: true),
  _merchant(
    'm2',
    'برجر الحريف',
    rating: 4.7,
    ratingCount: 210,
    minutes: 20,
    fee: 25,
  ),
  _merchant(
    'm3',
    'مطعم حلة مصريو',
    rating: 4.8,
    ratingCount: 180,
    isVerified: true,
    minutes: 15,
    fee: 20,
  ),
  _merchant(
    'm4',
    'بيتزا إيطاليانو',
    rating: 4.6,
    ratingCount: 96,
    minutes: 30,
    fee: 30,
  ),
];

class _FakeMerchantRepository implements MerchantRepository {
  @override
  Future<List<Merchant>> getMerchants({
    MerchantType? type,
    String? city,
    bool? isOpenNow,
    SearchFilter? filter,
    int limit = 20,
    int offset = 0,
  }) async => _merchants;

  @override
  Future<Merchant?> getMerchantById(String id) async =>
      _merchants.where((m) => m.id == id).firstOrNull;

  @override
  Future<List<NearbyMerchant>> getNearbyMerchants({
    required double latitude,
    required double longitude,
    int limit = 20,
  }) async => const [];

  @override
  Future<Map<String, FulfillmentType>> getFulfillmentTypes(
    Set<String> ids,
  ) async => const {};

  @override
  Future<List<Merchant>> getFeaturedMerchants() async => [_merchants.first];

  @override
  Future<List<Merchant>> searchMerchants(String query) async => _merchants;

  @override
  Future<List<Merchant>> getMerchantsByType(MerchantType type) async =>
      _merchants;
}

const _categories = <PlatformCategory>[
  PlatformCategory(
    id: 'c1',
    name: 'restaurant',
    nameAr: 'مطاعم',
    nameEn: 'Restaurants',
  ),
  PlatformCategory(
    id: 'c2',
    name: 'grocery',
    nameAr: 'سوبر ماركت',
    nameEn: 'Groceries',
    sortOrder: 1,
  ),
  PlatformCategory(
    id: 'c3',
    name: 'bakery',
    nameAr: 'مخبز',
    nameEn: 'Bakery',
    sortOrder: 2,
  ),
  PlatformCategory(
    id: 'c4',
    name: 'sweets',
    nameAr: 'حلويات',
    nameEn: 'Sweets',
    sortOrder: 3,
  ),
  PlatformCategory(
    id: 'c5',
    name: 'cafe',
    nameAr: 'كافيه',
    nameEn: 'Café',
    sortOrder: 4,
  ),
  PlatformCategory(
    id: 'c6',
    name: 'vegetables',
    nameAr: 'خضروات',
    nameEn: 'Vegetables',
    sortOrder: 5,
  ),
];

List<Override> _overrides({bool showCart = false}) {
  final serviceRepo = _MockCachedServiceRepo();
  when(() => serviceRepo.getCategories())
      .thenAnswer((_) async => serviceSamples);
  return [
    authStateProvider.overrideWith(_GuestAuth.new),
    userLocationProvider.overrideWith(_FakeLocationNotifier.new),
    homeAreaProvider.overrideWith(
      (ref) async => const HomeArea(
        regionId: 'r1',
        nameAr: 'منشية الشيخ عبد الرحمن',
        nameEn: 'Manshiyat El-Sheikh',
        markazAr: 'مركز كفر سعد',
        markazEn: 'Kafr Saad',
        governorateAr: 'دمياط',
        governorateEn: 'Damietta',
      ),
    ),
    nearbyMerchantsProvider.overrideWith((_) async => const <Merchant>[]),
    activeCategoriesProvider.overrideWith((_) async => _categories),
    discoveryEntriesProvider.overrideWith(
      (_) async => [for (final m in _merchants) MerchantDiscoveryEntry(m)],
    ),
    discoveryPlacementProvider.overrideWith(
      (_) async => const DiscoveryPlacement.unplaced([]),
    ),
    activeCampaignsProvider.overrideWith((_) async => const <Campaign>[]),
    unreadCountProvider.overrideWith((_) async => 0),
    unreadSupportCountProvider.overrideWith((_) => Stream.value(0)),
    // The customer shell renders the Founder bottom bar (2026-12-17);
    // the golden must show the bar the customer actually ships with.
    shellBottomNavStyleProvider.overrideWithValue(ShellBottomNavStyle.founder),
    shellFloatingPillProvider.overrideWithValue(
      showCart ? const CartFloatingPill() : null,
    ),
    unreadCountStreamProvider.overrideWith((_) => Stream.value(0)),
    cachedServiceBookingRepositoryProvider.overrideWithValue(serviceRepo),
    merchantRepositoryProvider.overrideWithValue(_FakeMerchantRepository()),
    favoriteRepositoryProvider.overrideWithValue(_FakeFavoriteRepository()),
    activeCartsProvider.overrideWithValue(
      showCart ? [_goldenCart()] : const [],
    ),
    cartItemCountProvider.overrideWithValue(showCart ? 1 : 0),
  ];
}

/// A customer nav tab with the real module's id, icon, priority and
/// localized label; only the home branch renders a real page, the
/// other branches are stubs that are never opened in these frames.
class _CustomerTab extends FeatureModule {
  _CustomerTab(
    this.id,
    this.path,
    this.priority,
    this.icon,
    this.label,
    this.page,
  );

  @override
  final String id;
  final String path;
  final int priority;
  @override
  final IconData icon;
  final String Function(AppLocalizations) label;
  final Widget page;

  @override
  String name(BuildContext context) => label(AppLocalizations.of(context));

  @override
  bool get isNavModule => true;

  @override
  int get navPriority => priority;

  @override
  StatefulShellBranch? buildBranch() => StatefulShellBranch(
    routes: [GoRoute(path: path, builder: (context, state) => page)],
  );
}

/// Harness-only, same pattern as work_requests_golden_test.dart:
/// production resolves the AppBar title and chip labels to the
/// platform font (raw AppTextStyles with no font family), which the
/// test engine renders as tofu boxes. Force Cairo here so the frame
/// shows the real Arabic text.
ThemeData _harnessTheme({required bool dark}) {
  final base = dark
      ? AppTheme.darkTheme(fontFamily: 'Cairo')
      : AppTheme.lightTheme(fontFamily: 'Cairo');
  return base.copyWith(
    chipTheme: base.chipTheme.copyWith(
      labelStyle: base.chipTheme.labelStyle?.copyWith(fontFamily: 'Cairo'),
      secondaryLabelStyle: base.chipTheme.secondaryLabelStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
  );
}

Widget _homeApp({required bool dark, double textScale = 1.0}) {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      FeatureRegistry.instance.buildShellRoute(),
      GoRoute(
        path: '/market',
        builder: (context, state) => const CommerceDiscoveryPage(),
      ),
    ],
  );
  return ProviderScope(
    overrides: _overrides(showCart: true),
    child: RepaintBoundary(
      key: const ValueKey('capture'),
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: _harnessTheme(dark: dark),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
}

Widget _discoveryApp({required bool dark}) {
  final router = GoRouter(
    initialLocation: '/market?type=restaurant',
    routes: [
      GoRoute(
        path: '/market',
        builder: (context, state) => const CommerceDiscoveryPage(),
      ),
    ],
  );
  return ProviderScope(
    overrides: _overrides(),
    child: RepaintBoundary(
      key: const ValueKey('capture'),
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: _harnessTheme(dark: dark),
        routerConfig: router,
      ),
    ),
  );
}

/// Pump past the entrance animations (fade-ins, card reveal, shell
/// tween) and let the real asset/network images decode, without
/// pumpAndSettle: the discovery carousel keeps a 4s auto-scroll timer
/// alive on purpose.
Future<void> _settle(WidgetTester tester, {required bool dark}) async {
  await tester.pump(const Duration(milliseconds: 100));
  final ctx = tester.element(find.byKey(const ValueKey('capture')));
  await tester.runAsync(() async {
    final brightness = dark ? Brightness.dark : Brightness.light;
    await precacheImage(AssetImage(HomeGlass.backgroundAsset(brightness)), ctx);
    await precacheImage(AssetImage(HomeGlass.heroAsset(brightness)), ctx);
    await precacheImage(
      AssetImage(
        dark
            ? 'assets/branding/logo_horizontal_light.webp'
            : 'assets/branding/logo_horizontal.webp',
      ),
      ctx,
    );
    // The widths the premium card (360), the featured MerchantCard
    // (340) and the most-requested carousel (560) decode at.
    for (final width in [340, 360, 560]) {
      await precacheImage(
        ResizeImage(const NetworkImage(_imageUrl), width: width),
        ctx,
      );
    }
  });
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Dispose the tree and flush the carousel's pending auto-scroll
/// delay so no timer outlives the test.
Future<void> _teardown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 600, 700, 800, 900],
      materialIcons: true,
    );
    FeatureRegistry.instance
      ..registerAll([
        _CustomerTab(
          'home',
          '/home',
          10,
          Icons.home_outlined,
          (l10n) => l10n.home,
          const HomePage(),
        ),
        _CustomerTab(
          'search',
          '/search',
          20,
          Icons.search_rounded,
          (l10n) => l10n.search,
          const Scaffold(body: SizedBox.shrink()),
        ),
        _CustomerTab(
          'profile',
          '/profile',
          40,
          Icons.person_outline_rounded,
          (l10n) => l10n.profile,
          const Scaffold(body: SizedBox.shrink()),
        ),
      ])
      ..freeze();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = _FakeHttpOverrides(_pizzaBytes());
    addTearDown(() => HttpOverrides.global = null);
  });

  for (final dark in [false, true]) {
    final variant = dark ? 'dark' : 'light';

    testWidgets('home body golden, panel closed (ar $variant)', (tester) async {
      setGoldenViewport(tester, size: const Size(390, 844));
      await tester.pumpWidget(_homeApp(dark: dark));
      await _settle(tester, dark: dark);

      // The approved main screen, panel closed: headline under the
      // hero, tiles with the label under the icon, the «اكتشف
      // الأفضل» tabs with الأعلى تقييماً selected, premium cards and
      // the customer floating icon row. The search panel is not open.
      expect(find.byKey(const ValueKey('home-search-panel')), findsNothing);
      expect(find.text('دلوقتي .. كل اللي محتاجه'), findsOneWidget);
      expect(find.text('مطاعم • متاجر • خدمات .. وأكثر'), findsOneWidget);
      expect(find.text('مطاعم'), findsWidgets);
      expect(find.text('سوبر ماركت'), findsOneWidget);
      expect(find.text('اكتشف الأفضل'), findsOneWidget);
      expect(find.text('الأعلى تقييمًا'), findsOneWidget);
      expect(find.text('الأكثر طلباً'), findsOneWidget);
      expect(find.text('المفضلة'), findsOneWidget);
      expect(find.byType(PremiumMerchantCard), findsWidgets);
      expect(find.byKey(const ValueKey('cart-floating-pill')), findsOneWidget);
      final nav = tester.getRect(find.byType(FounderGlassNav));
      final pill = tester.getRect(
        find.byKey(const ValueKey('cart-floating-pill')),
      );
      expect(nav.top - pill.bottom, 12);
      final shellBody = tester.getRect(find.byType(StatefulNavigationShell));
      expect(shellBody.bottom, greaterThan(nav.top));
      expect(find.text('كشري أبو طارق'), findsOneWidget);
      // Founder floating icon row: four icon destinations, no text labels.
      expect(find.byType(FounderGlassNav), findsOneWidget);
      for (final key in const [
        'founder-nav-home',
        'founder-nav-cart',
        'founder-nav-orders',
        'founder-nav-profile',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      expect(tester.takeException(), isNull);

      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/home_body_ar_$variant.png',
      );
      await _teardown(tester);
    });

    testWidgets('home body golden at 320x568, scale 2.0 (ar $variant)', (
      tester,
    ) async {
      setGoldenViewport(tester, size: const Size(320, 568));
      await tester.pumpWidget(_homeApp(dark: dark, textScale: 2.0));
      await _settle(tester, dark: dark);
      expect(find.byType(FounderGlassNav), findsOneWidget);
      for (final key in const [
        'founder-nav-home',
        'founder-nav-cart',
        'founder-nav-orders',
        'founder-nav-profile',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      final nav = tester.getRect(find.byType(FounderGlassNav));
      final pill = tester.getRect(
        find.byKey(const ValueKey('cart-floating-pill')),
      );
      expect(nav.top - pill.bottom, 12);
      final shellBody = tester.getRect(find.byType(StatefulNavigationShell));
      expect(shellBody.bottom, greaterThan(nav.top));
      final homeDestination = find.byKey(const ValueKey('founder-nav-home'));
      // The selected glyph is painted in four copies - a wide glow, a tight
      // glow, a reverse-tone ring, and the glyph itself. What this guard is for
      // has not changed: the layer that actually paints has to be the size we
      // think it is, not just some layer. The two glows sit under an
      // ImageFiltered inside this destination; the ring and the painting layer
      // sit directly in the glyph's Stack.
      final layers = find
          .descendant(
            of: homeDestination,
            matching: find.byWidgetPredicate(
              (widget) => widget is Icon && widget.icon == Icons.home_rounded,
            ),
          )
          .evaluate()
          .toList();
      expect(layers.length, 4, reason: 'selected glyph layers');
      // A glow copy is the Icon under an ImageFiltered inside this
      // destination. The walk stops at the destination itself, so a blur
      // further up the page can never be mistaken for the glyph's own.
      bool sitsUnderBlur(Element element) {
        var blurred = false;
        element.visitAncestorElements((ancestor) {
          if (ancestor.widget is ImageFiltered) {
            blurred = true;
            return false;
          }
          return ancestor.widget.key != const ValueKey('founder-nav-home');
        });
        return blurred;
      }

      final painting = <Icon>[];
      final glowing = <Icon>[];
      final rings = <Icon>[];
      for (final element in layers) {
        final icon = element.widget as Icon;
        if (sitsUnderBlur(element)) {
          glowing.add(icon);
        } else if (icon.size == FounderGlassNav.glyphSize) {
          painting.add(icon);
        } else {
          rings.add(icon);
        }
      }
      // Two blurred copies at the glyph size: the wide glow and the tight glow.
      expect(glowing.length, 2, reason: 'wide glow and tight glow');
      expect(
        glowing.every((icon) => icon.size == FounderGlassNav.glyphSize),
        isTrue,
        reason: 'both glows are the glyph size',
      );
      // Exactly one unblurred layer at the glyph size, and it is the one that
      // paints. A blurred glyph, or a glyph of another size, fails here.
      expect(painting.length, 1, reason: 'exactly one unblurred layer paints');
      expect(
        painting.single.size,
        FounderGlassNav.glyphSize,
        reason: 'the layer that paints is the size we think it is',
      );
      // One unblurred ring, larger than the glyph. Removing it, blurring it or
      // resizing it fails here.
      expect(rings.length, 1, reason: 'one reverse-tone ring');
      expect(
        rings.single.size,
        FounderGlassNav.glyphSize + 3.65,
        reason: 'the ring sits 1.25dp proud of the glyph on each side',
      );
      expect(tester.takeException(), isNull);
      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/home_nav_320_scale20_ar_$variant.png',
      );
      await _teardown(tester);
    });

    testWidgets('restaurants discovery golden (ar $variant)', (tester) async {
      setGoldenViewport(tester, size: const Size(390, 844));
      await tester.pumpWidget(_discoveryApp(dark: dark));
      await _settle(tester, dark: dark);

      // Scroll the real list until the premium tabs and the
      // horizontal premium cards under them are in frame, as in the
      // approved restaurants screen.
      await tester.scrollUntilVisible(
        find.byType(PremiumDiscoveryTabs),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // One more nudge so a full card row sits under the tabs.
      await tester.drag(find.byType(ListView).first, const Offset(0, -160));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.byType(PremiumDiscoveryTabs), findsOneWidget);
      // Scoped to the tabs: «الأكثر طلباً» is also a section header
      // further up the same list.
      for (final label in ['الأعلى تقييمًا', 'الأكثر طلباً', 'المفضلة']) {
        expect(
          find.descendant(
            of: find.byType(PremiumDiscoveryTabs),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }
      expect(find.byType(PremiumMerchantCard), findsWidgets);
      expect(tester.takeException(), isNull);

      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/restaurants_discovery_ar_$variant.png',
      );
      await _teardown(tester);
    });
  }

  for (final bottomInset in [0.0, 34.0]) {
    testWidgets(
      'home last card clears the bottom nav at ${bottomInset.toInt()}dp inset',
      (tester) async {
        setGoldenViewport(tester, size: const Size(320, 568));
        tester.view.padding = FakeViewPadding(bottom: bottomInset);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_homeApp(dark: false));
        await _settle(tester, dark: false);

        final lastCard = find.byType(PremiumMerchantCard).last;
        expect(find.byType(PremiumMerchantCard), findsWidgets);
        final homeScroll = find
            .descendant(
              of: find.byType(CustomScrollView).first,
              matching: find.byType(Scrollable),
            )
            .first;
        final position = tester.state<ScrollableState>(homeScroll).position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();

        final navRect = tester.getRect(find.byType(FounderGlassNav));
        final lastCardRect = tester.getRect(lastCard);
        expect(
          lastCardRect.bottom,
          lessThanOrEqualTo(navRect.top),
          reason:
              'last home card intersects the bottom nav at a $bottomInset dp bottom inset',
        );
        final requiredInsetClearance = bottomInset;
        expect(
          lastCardRect.bottom,
          lessThanOrEqualTo(navRect.top - requiredInsetClearance),
          reason:
              'last home card does not clear the bottom nav by the $bottomInset dp system inset',
        );
        expect(tester.takeException(), isNull);
        await _teardown(tester);
      },
    );
  }
}
