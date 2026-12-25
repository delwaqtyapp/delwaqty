import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/favorite_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/favorites_page.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_review_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/my_service_bookings_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/my_reservations_page.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/customer_error_frame.dart';
import '../../helpers/golden_harness.dart';

// The frames #2039 exists to answer for: three screens whose failed read used to
// be a dead end, rendered at 320dp, text scale 2.0, Arabic, with the app's real
// bottom bar over them. What the frames settle: whether the Arabic retry label
// fits the action at this width, whether the action sits above the bar or behind
// it, and whether art, message and action together overflow the shorter
// viewport.

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  testWidgets('favorites services tab, error state (ar 320 2x)', (
    tester,
  ) async {
    await pumpCustomerErrorFrame(
      tester,
      page: const FavoritesPage(),
      overrides: [
        authStateProvider.overrideWith(_GoldenSignedInAuth.new),
        favoriteRepositoryProvider.overrideWithValue(_FailingFavorites()),
      ],
    );
    // The services tab is the third; the error there comes from the favourites
    // read its provider awaits, which is why its retry invalidates both.
    await tester.tap(find.byType(Tab).last);
    await settleCustomerErrorState(tester);

    expect(find.byType(ErrorState), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectCustomerErrorGolden(
      tester,
      'goldens/error_favorites_services_320_ar_2x.png',
    );
  });

  testWidgets('my reservations, error state (ar 320 2x)', (tester) async {
    await pumpCustomerErrorFrame(
      tester,
      page: const MyReservationsPage(),
      overrides: [
        authStateProvider.overrideWith(_GoldenSignedInAuth.new),
        myReservationsProvider.overrideWith((ref) async {
          throw Exception('reservations read failed');
        }),
      ],
    );

    final state = tester.widget<PremiumEmptyState>(
      find.byType(PremiumEmptyState),
    );
    expect(
      state.onAction,
      isNotNull,
      reason: 'the retry is the point of #2039',
    );
    expect(tester.takeException(), isNull);
    await expectCustomerErrorGolden(
      tester,
      'goldens/error_reservations_320_ar_2x.png',
    );
  });

  testWidgets('my service bookings, error state (ar 320 2x)', (tester) async {
    await pumpCustomerErrorFrame(
      tester,
      page: const MyServiceBookingsPage(),
      overrides: [
        authStateProvider.overrideWith(_GoldenSignedInAuth.new),
        myServiceBookingsProvider.overrideWith((ref) async {
          throw Exception('bookings read failed');
        }),
        myServiceReviewsProvider.overrideWith((ref) async => const {}),
      ],
    );

    final state = tester.widget<PremiumEmptyState>(
      find.byType(PremiumEmptyState),
    );
    expect(
      state.onAction,
      isNotNull,
      reason: 'the retry is the point of #2039',
    );
    expect(tester.takeException(), isNull);
    await expectCustomerErrorGolden(
      tester,
      'goldens/error_service_bookings_320_ar_2x.png',
    );
  });
}

class _GoldenSignedInAuth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: 'customer-1',
      email: 'test@example.com',
      createdAt: DateTime(2026, 1, 1),
    ),
  );
}

class _FailingFavorites implements FavoriteRepository {
  @override
  Future<List<Favorite>> getFavorites({FavoriteType? type}) async =>
      throw Exception('favourites read failed');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
