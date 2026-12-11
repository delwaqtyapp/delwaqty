import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/product_repository.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/golden_harness.dart';

// Rect assertion for the "see all results" call to action (acceptance
// gate, #1764): the number to be judged is the rect of the
// homeSearchSeeAll button inside the rect of the screen at 320dp /
// text scale 2. It stays correct after any re-render and fails loudly
// when the layout moves.
//
// This lives in its own file on purpose: the golden-regeneration job
// runs only home_search_panel_golden_test.dart, so a failing assertion
// here must not block golden generation. The setup below is the same
// app the golden tests pump (guest auth, fixed area/categories/merchants,
// one fake product), trimmed to what this assertion needs.

const _imageUrl = 'https://cdn.delwaqty.test/veggie-pizza.png';
const _recentsKey = 'home_search_recents_v1_guest';

Uint8List _pizzaBytes() =>
    File('test/features/customer/home/fixtures/pizza.png').readAsBytesSync();

class _FakeHttpClient extends Fake implements HttpClient {
  _FakeHttpClient(this.bytes);

  final Uint8List bytes;

  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeRequest(bytes);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeRequest(bytes);
}

class _FakeRequest extends Fake implements HttpClientRequest {
  _FakeRequest(this.bytes);

  final Uint8List bytes;

  @override
  Future<HttpClientResponse> close() async => _FakeResponse(bytes);
}

class _FakeResponse extends Fake implements HttpClientResponse {
  _FakeResponse(this.bytes);

  final Uint8List bytes;

  @override
  int get statusCode => 200;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes)
      .listen(onData, onError: onError, onDone: onDone, cancelOnError: false);
}

class _GuestAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

class _FakeProductRepository implements ProductRepository {
  @override
  Future<List<Product>> searchProducts(
    String query, {
    String? merchantId,
  }) async => [
    Product(
      id: 'p1',
      merchantId: 'm1',
      categoryId: 'c1',
      name: 'بيتزا خضار Veggie Pizza',
      price: 85,
      imageUrl: _imageUrl,
      createdAt: DateTime(2024),
    ),
  ];

  @override
  Future<List<Product>> getProducts({
    required String merchantId,
    String? categoryId,
    bool? isAvailable,
    int limit = 20,
    int offset = 0,
  }) => throw UnimplementedError();

  @override
  Future<Product?> getProductById(String id) => throw UnimplementedError();

  @override
  Future<List<Product>> getFeaturedProducts(String merchantId) =>
      throw UnimplementedError();

  @override
  Future<List<String>> getProductCategories(String merchantId) async => [];
}

List<Override> _overrides(AuthStateNotifier auth) => [
  authStateProvider.overrideWith(() => auth),
  homeAreaProvider.overrideWith((ref) async {
    await ref.watch(homeConfirmDoneProvider.future);
    return const HomeArea(
      regionId: 'r1',
      nameAr: 'منشية الشيخ عبد الرحمن',
      nameEn: 'Manshiyat El-Sheikh',
      markazAr: 'مركز كفر سعد',
      markazEn: 'Kafr Saad',
      governorateAr: 'دمياط',
      governorateEn: 'Damietta',
      doubtful: false,
      autoDetected: false,
    );
  }),
  activeCategoriesProvider.overrideWith(
    (ref) async => [
      const PlatformCategory(
        id: 'c1',
        name: 'pizza',
        nameAr: 'بيتزا',
        nameEn: 'Pizza',
      ),
    ],
  ),
  discoveryEntriesProvider.overrideWith(
    (ref) async => [
      MerchantDiscoveryEntry(
        Merchant(
          id: 'm1',
          name: 'Pizza Hub',
          type: MerchantType.restaurant,
          latitude: 30.04,
          longitude: 31.24,
          rating: 4.6,
          ratingCount: 210,
          isOpenNow: true,
          city: 'Damietta',
          createdAt: DateTime(2024),
        ),
      ),
      MerchantDiscoveryEntry(
        Merchant(
          id: 'm2',
          name: 'بيتزا النيل',
          type: MerchantType.restaurant,
          latitude: 30.05,
          longitude: 31.25,
          rating: 4.2,
          ratingCount: 96,
          isOpenNow: true,
          city: 'دمياط',
          createdAt: DateTime(2024),
        ),
      ),
    ],
  ),
  nearbyMerchantsProvider.overrideWith((ref) async => const <Merchant>[]),
  productRepositoryProvider.overrideWithValue(_FakeProductRepository()),
];

Widget _app({
  required String locale,
  required bool dark,
  AuthStateNotifier? auth,
  Size size = const Size(360, 780),
  double scale = 1,
}) {
  return ProviderScope(
    overrides: _overrides(auth ?? _GuestAuth()),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: dark
          ? AppTheme.darkTheme(fontFamily: 'Cairo')
          : AppTheme.lightTheme(fontFamily: 'Cairo'),
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: Builder(
          builder: (context) => Scaffold(
            body: SingleChildScrollView(
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: const HomeTopArea(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _openPanel(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  if (find.byKey(const ValueKey('home-search-panel')).evaluate().isEmpty) {
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pump(const Duration(milliseconds: 350));
  }
}

Future<void> _typeQuery(WidgetTester tester, String query) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey('home-search-panel')),
      matching: find.byType(TextField),
    ),
    query,
  );
  await tester.pump(const Duration(milliseconds: 350));
  final ctx = tester.element(find.byKey(const ValueKey('home-search-panel')));
  await tester.runAsync(() async {
    await precacheImage(
      ResizeImage(const NetworkImage(_imageUrl), width: 36),
      ctx,
    );
  });
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = _FakeHttpOverrides(_pizzaBytes());
    addTearDown(() => HttpOverrides.global = null);
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
  });

  testWidgets(
    'see-all button rect is inside the screen rect at 320dp text scale 2 (ar)',
    (tester) async {
      setGoldenViewport(tester, size: const Size(320, 700));
      await tester.pumpWidget(
        _app(locale: 'ar', dark: false, size: const Size(320, 700), scale: 2),
      );
      await _openPanel(tester);
      await _typeQuery(tester, 'بيتزا');
      expect(tester.takeException(), isNull);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(HomeTopArea)),
      )!;
      expect(find.text(l10n.homeSearchSeeAll), findsOneWidget);
      final buttonRect = tester.getRect(find.text(l10n.homeSearchSeeAll));
      const screenRect = Rect.fromLTWH(0, 0, 320, 700);
      // ignore: avoid_print
      print('CTA_RECT button=$buttonRect screen=$screenRect');
      expect(
        screenRect.contains(buttonRect.topLeft) &&
            screenRect.contains(buttonRect.bottomRight),
        isTrue,
        reason:
            'homeSearchSeeAll button rect $buttonRect is not inside screen '
            'rect $screenRect at 320/2.0',
      );
    },
  );
}

class _FakeHttpOverrides extends HttpOverrides {
  _FakeHttpOverrides(this.bytes);

  final Uint8List bytes;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _FakeHttpClient(bytes);
}
