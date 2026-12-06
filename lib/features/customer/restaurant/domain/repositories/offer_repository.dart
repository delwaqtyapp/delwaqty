import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/home/domain/entities/weekly_market_offer.dart';

abstract interface class OfferRepository {
  Future<List<Offer>> getOffers(String merchantId);
  Future<List<Offer>> getBranchOffers(String branchId);
  Future<List<Offer>> getCategoryOffers(String categoryId);
  Future<List<Offer>> getAutomaticOffers(String merchantId);
  Future<List<Offer>> getActiveOffers(String merchantId);
  /// The current market's offers (migration 756): approved + active +
  /// automatic + opted-in, ordered by discount first. Empty when there is
  /// no market this week.
  Future<List<WeeklyMarketOffer>> getWeeklyMarketOffers();
  Future<Offer?> getOfferById(String id);
  Future<Offer> createOffer(Offer offer);
  Future<Offer> updateOffer(Offer offer);
  Future<void> deleteOffer(String id);
  Future<double> calculateDiscount(
    String offerId,
    double orderTotal,
    List<PricedOrderLine> lines,
  );
}
