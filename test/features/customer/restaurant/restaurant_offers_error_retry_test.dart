import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/offer_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_offers_page.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The offers read is bounded now, so a stalled connection ends here. It has to
/// end on something the customer can act on: a failed read with no retry is the
/// same lost screen with a shorter wait.
void main() {
  testWidgets('a failed offers read offers a retry, and the retry re-reads', (
    tester,
  ) async {
    final repo = _ThrowingOffers();
    await tester.pumpWidget(
      ProviderScope(
        // Riverpod retries a failed provider on a backoff, which would keep
        // reading while this test counts. One failure, one retry, counted.
        retry: (count, error) => null,
        overrides: [offerRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const RestaurantOffersPage(merchantId: 'm1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsOneWidget);
    final retry = find.descendant(
      of: find.byType(ErrorState),
      matching: find.byType(FilledButton),
    );
    expect(retry, findsOneWidget, reason: 'a dead end is not an error state');

    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(repo.calls, 2, reason: 'the retry reads again');
  });
}

class _ThrowingOffers implements OfferRepository {
  int calls = 0;

  @override
  Future<List<Offer>> getActiveOffers(String merchantId) async {
    calls++;
    throw Exception('offers read failed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
