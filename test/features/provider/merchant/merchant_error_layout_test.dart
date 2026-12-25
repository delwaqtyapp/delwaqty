import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/offer_repository.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart'
    show offerRepositoryProvider;
import 'package:delwaqty/features/provider/capability/domain/provider_capability.dart';
import 'package:delwaqty/features/provider/capability/domain/provider_profile.dart';
import 'package:delwaqty/features/provider/capability/presentation/providers/provider_capability_providers.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_offers_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_products_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_storefront_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/features/provider/services/domain/provider_service_info.dart';
import 'package:delwaqty/features/provider/services/presentation/pages/provider_services_page.dart';
import 'package:delwaqty/features/provider/services/presentation/providers/provider_service_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/golden_harness.dart';

ThemeData _merchantTestTheme() {
  final theme = AppTheme.lightTheme(fontFamily: 'Cairo');
  return theme.copyWith(
    appBarTheme: theme.appBarTheme.copyWith(
      titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
  );
}

class _EmptyOfferRepository implements OfferRepository {
  @override
  Future<List<Offer>> getOffers(String merchantId) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingOfferRepository implements OfferRepository {
  @override
  Future<List<Offer>> getOffers(String merchantId) async {
    throw StateError('test offers load failure');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpPage(
  WidgetTester tester,
  Widget page, {
  required List<Override> overrides,
  double textScale = 2,
}) async {
  setGoldenViewport(tester, size: const Size(320, 640));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        sharedPreferencesProvider.overrideWithValue(
          SharedPreferencesService(prefs),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: _merchantTestTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await drainSystemFontsChange(tester);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

void _expectErrorCopyAndRetryVisible(
  WidgetTester tester, {
  required Finder message,
  required Finder retry,
  required double textScale,
  required String pageName,
}) {
  final scrollable = find.ancestor(
    of: message,
    matching: find.byType(SingleChildScrollView),
  );
  expect(scrollable, findsOneWidget, reason: pageName);
  final viewport = tester.getRect(scrollable);
  final messageRect = tester.getRect(message);
  final retryRect = tester.getRect(retry);
  for (final rect in [messageRect, retryRect]) {
    expect(rect.left, greaterThanOrEqualTo(viewport.left));
    expect(rect.right, lessThanOrEqualTo(viewport.right));
    expect(rect.top, greaterThanOrEqualTo(viewport.top));
    expect(
      rect.bottom,
      lessThanOrEqualTo(viewport.bottom),
      reason:
          '$pageName at ${textScale}x must show the whole error state without scrolling',
    );
  }

  final fab = find.byType(FloatingActionButton);
  if (fab.evaluate().isNotEmpty) {
    final fabRect = tester.getRect(fab);
    expect(messageRect.overlaps(fabRect), isFalse, reason: pageName);
    expect(retryRect.overlaps(fabRect), isFalse, reason: pageName);
  } else {
    expect(
      textScale,
      greaterThanOrEqualTo(3),
      reason:
          '$pageName keeps its add shortcut unless the 3x fallback is needed',
    );
  }
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  testWidgets('offers error and retry clear the FAB at 2x and 3x', (
    tester,
  ) async {
    for (final scale in [2.0, 3.0]) {
      await _pumpPage(
        tester,
        const MerchantOffersPage(),
        textScale: scale,
        overrides: [
          providerMerchantIdProvider.overrideWith((ref) async => 'merchant-1'),
          offerRepositoryProvider.overrideWithValue(_FailingOfferRepository()),
        ],
      );

      final l10n = AppLocalizations.of(
        tester.element(find.byType(MerchantOffersPage)),
      );
      final message = find.text(l10n.errorLoading);
      final retry = find.widgetWithText(FilledButton, l10n.retry);
      expect(message, findsOneWidget);
      expect(retry, findsOneWidget);
      expect(find.byType(GenieArt), findsNothing);
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );
      _expectErrorCopyAndRetryVisible(
        tester,
        message: message,
        retry: retry,
        textScale: scale,
        pageName: 'offers',
      );
    }
  });

  testWidgets('products error and retry clear the FAB at 2x and 3x', (
    tester,
  ) async {
    for (final scale in [2.0, 3.0]) {
      await _pumpPage(
        tester,
        const MerchantProductsPage(),
        textScale: scale,
        overrides: [
          merchantProductsProvider.overrideWith((ref) async {
            throw StateError('test products load failure');
          }),
          providerProfileProvider.overrideWithValue(
            ProviderProfile.forCategory(ProviderCategory.restaurant),
          ),
        ],
      );

      final l10n = AppLocalizations.of(
        tester.element(find.byType(MerchantProductsPage)),
      );
      final message = find.text(l10n.errorLoading);
      final retry = find.widgetWithText(FilledButton, l10n.retry);
      expect(message, findsOneWidget);
      expect(retry, findsOneWidget);
      expect(find.byType(GenieArt), findsNothing);
      expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo', 'MaterialIcons'},
      );
      _expectErrorCopyAndRetryVisible(
        tester,
        message: message,
        retry: retry,
        textScale: scale,
        pageName: 'products',
      );
    }
  });

  testWidgets('data-empty offers and products keep only inline add actions', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      const MerchantOffersPage(),
      overrides: [
        providerMerchantIdProvider.overrideWith((ref) async => 'merchant-1'),
        offerRepositoryProvider.overrideWithValue(_EmptyOfferRepository()),
      ],
    );
    final offersL10n = AppLocalizations.of(
      tester.element(find.byType(MerchantOffersPage)),
    );
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(
      find.widgetWithText(FilledButton, offersL10n.addOffer),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpPage(
      tester,
      const MerchantProductsPage(),
      overrides: [
        merchantProductsProvider.overrideWith((ref) async => []),
        providerProfileProvider.overrideWithValue(
          ProviderProfile.forCategory(ProviderCategory.restaurant),
        ),
      ],
    );
    final productsL10n = AppLocalizations.of(
      tester.element(find.byType(MerchantProductsPage)),
    );
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(
      find.widgetWithText(FilledButton, productsL10n.addProduct),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  });

  testWidgets('storefront load error uses the shared genie state', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      const MerchantStorefrontPage(),
      overrides: [
        storefrontProvider.overrideWith((ref) async {
          throw StateError('test storefront load failure');
        }),
        workingHoursProvider.overrideWith((ref) async => []),
      ],
    );

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MerchantStorefrontPage)),
    );
    expect(find.byType(PremiumEmptyState), findsOneWidget);
    expect(find.byType(GenieArt), findsOneWidget);
    expect(find.text(l10n.error), findsOneWidget);
    expect(find.text(l10n.errorLoading), findsOneWidget);
    expect(find.widgetWithText(FilledButton, l10n.retry), findsOneWidget);
    expectEveryGlyphHasALoadedFont(
      tester,
      loadedFamilies: const {'Cairo', 'MaterialIcons'},
    );
  });

  testWidgets('provider services empty state differs from the page title', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      const ProviderServicesPage(),
      overrides: [
        providerProfileProvider.overrideWithValue(
          ProviderProfile.forCategory(ProviderCategory.homeServices),
        ),
        providerServiceInfoProvider.overrideWith((ref) async => []),
      ],
    );

    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProviderServicesPage)),
    );
    expect(find.byType(PremiumEmptyState), findsOneWidget);
    expect(find.text(l10n.provMyServicesPrices), findsOneWidget);
    expect(find.text(l10n.provTabMyServices), findsOneWidget);
    expect(find.text(l10n.provEmptyServices), findsOneWidget);
    expect(find.widgetWithText(FilledButton, l10n.refresh), findsOneWidget);
    expectEveryGlyphHasALoadedFont(
      tester,
      loadedFamilies: const {'Cairo', 'MaterialIcons'},
    );
  });
}
