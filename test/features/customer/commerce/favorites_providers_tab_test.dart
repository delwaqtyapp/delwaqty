import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/favorite_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/product_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/favorites_page.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/features/customer/home_services/domain/repositories/service_booking_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _SignedInAuth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: 'user-1',
      email: 'test@example.com',
      createdAt: DateTime(2026, 12, 25),
    ),
  );
}

class _FavRepo extends Mock implements FavoriteRepository {}

class _BookingRepo extends Mock implements ServiceBookingRepository {}

class _MerchantRepo extends Mock implements MerchantRepository {}

class _ProductRepo extends Mock implements ProductRepository {}

void main() {
  testWidgets('a favorited provider shows in its own tab and opens the '
      'provider listing', (tester) async {
    final favRepo = _FavRepo();
    when(() => favRepo.getFavorites(type: any(named: 'type'))).thenAnswer(
      (_) async => [
        Favorite(
          id: 'f1',
          targetId: 'prov-1',
          type: FavoriteType.provider,
          createdAt: DateTime(2026, 12, 1),
        ),
      ],
    );

    final bookingRepo = _BookingRepo();
    when(() => bookingRepo.getProvider('prov-1')).thenAnswer(
      (_) async => ServiceProvider(
        id: 'prov-1',
        name: 'Ustaz Mahmoud',
        categoryType: ServiceCategoryType.plumbing,
        rating: 4.6,
        ratingCount: 12,
        createdAt: DateTime(2026, 1, 1),
      ),
    );

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_SignedInAuth.new),
          favoriteRepositoryProvider.overrideWithValue(favRepo),
          serviceBookingRepositoryProvider.overrideWithValue(bookingRepo),
          merchantRepositoryProvider.overrideWithValue(_MerchantRepo()),
          productRepositoryProvider.overrideWithValue(_ProductRepo()),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FavoritesPage(),
        ),
      ),
    );
    // Shimmer and fade animations never settle, so pump fixed frames.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tester.tap(find.text('Merchants (services)'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.text('Ustaz Mahmoud'), findsOneWidget);
    expect(find.text('Plumbing'), findsOneWidget);
  });

  testWidgets('the providers tab empty state talks about providers only', (
    tester,
  ) async {
    final favRepo = _FavRepo();
    when(() => favRepo.getFavorites(type: any(named: 'type')))
        .thenAnswer((_) async => <Favorite>[]);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_SignedInAuth.new),
          favoriteRepositoryProvider.overrideWithValue(favRepo),
          serviceBookingRepositoryProvider.overrideWithValue(_BookingRepo()),
          merchantRepositoryProvider.overrideWithValue(_MerchantRepo()),
          productRepositoryProvider.overrideWithValue(_ProductRepo()),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FavoritesPage(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tester.tap(find.text('Merchants (services)'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(
      find.text('Tap the heart on any merchant to save it here.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Tap the heart icon on any merchant or product to save it here.',
      ),
      findsNothing,
    );
  });

  testWidgets('Arabic providers tab empty state names service providers', (
    tester,
  ) async {
    final favRepo = _FavRepo();
    when(() => favRepo.getFavorites(type: any(named: 'type')))
        .thenAnswer((_) async => <Favorite>[]);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_SignedInAuth.new),
          favoriteRepositoryProvider.overrideWithValue(favRepo),
          serviceBookingRepositoryProvider.overrideWithValue(_BookingRepo()),
          merchantRepositoryProvider.overrideWithValue(_MerchantRepo()),
          productRepositoryProvider.overrideWithValue(_ProductRepo()),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FavoritesPage(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tester.tap(find.text('الخدمات'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    final providerMessageFinder = find.textContaining('اضغط على أيقونة القلب');
    expect(providerMessageFinder, findsOneWidget);
    final providerMessage = tester.widget<Text>(providerMessageFinder).data!;
    expect(providerMessage, contains('مزود خدمة'));
    expect(providerMessage, isNot(contains('تاجر')));
  });
}
