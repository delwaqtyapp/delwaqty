// Weekly-market providers (migration 754). One provider shared by the home
// section and the dedicated page, so both screens can never disagree about
// what the market is this week.
//
// Target path: lib/features/customer/home/presentation/providers/weekly_market_providers.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/customer/home/domain/entities/weekly_market_offer.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/offer_repository.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';

/// The current market's offers (approved + active + automatic + opted-in),
/// ordered by discount first. Empty when there is no market this week.
/// The home section hides itself on empty/error; the dedicated page shows
/// the empty state.
final weeklyMarketOffersProvider =
    FutureProvider<List<WeeklyMarketOffer>>((ref) async {
      final repo = ref.watch(offerRepositoryProvider);
      return repo.getWeeklyMarketOffers();
    });
