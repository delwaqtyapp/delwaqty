// WeeklyMarketOffer — one row from the list_weekly_market_offers RPC
// (migration 756). A plain immutable value class (no codegen): the RPC
// returns the offer columns plus merchant_name, market_date and is_live,
// which the Offer entity does not carry.
//
// Target path: lib/features/customer/home/domain/entities/weekly_market_offer.dart
import 'package:delwaqty/core/utils/row_parsing.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';

class WeeklyMarketOffer {
  const WeeklyMarketOffer({
    required this.offer,
    required this.merchantName,
    required this.marketDate,
    required this.isLive,
  });

  /// The market offer itself (offer_id is the offers.id).
  final Offer offer;

  /// Merchant display name (merchants.name, joined server-side).
  final String merchantName;

  /// This week's market day (today if today is the market day, else the
  /// NEXT market day, Africa/Cairo). All rows share one market_date.
  final DateTime marketDate;

  /// True when today IS the market day (the market is live right now).
  final bool isLive;

  factory WeeklyMarketOffer.fromRow(Map<String, dynamic> row) {
    final id = safeId(row, 'offer_id');
    if (id == null) {
      throw const FormatException('weekly market row has no offer_id');
    }
    final offer = Offer(
      id: id,
      merchantId: safeString(row, 'merchant_id'),
      branchId: row['branch_id'] as String?,
      categoryId: row['category_id'] as String?,
      title: safeString(row, 'title'),
      description: row['description'] as String?,
      discountType: row['discount_type'] as String? ?? 'percentage',
      discountValue: safeDouble(row, 'discount_value'),
      minimumOrder: safeDouble(row, 'minimum_order'),
      maximumDiscount: row['maximum_discount'] != null
          ? safeDouble(row, 'maximum_discount')
          : null,
      productIds: row['product_ids'] != null
          ? List<String>.from(row['product_ids'] as List)
          : [],
      isActive: row['is_active'] as bool? ?? true,
      isAutomatic: row['is_automatic'] as bool? ?? false,
      weeklyMarket: row['is_weekly_market'] as bool? ?? false,
      startsAt: safeDateTime(row, 'starts_at'),
      expiresAt: safeDateTime(row, 'expires_at'),
      createdAt:
          safeDateTime(row, 'created_at') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
    return WeeklyMarketOffer(
      offer: offer,
      merchantName: safeString(row, 'merchant_name'),
      marketDate:
          safeDateTime(row, 'market_date') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isLive: row['is_live'] as bool? ?? false,
    );
  }
}
