import 'package:freezed_annotation/freezed_annotation.dart';

part 'offer.freezed.dart';
part 'offer.g.dart';

@freezed
abstract class Offer with _$Offer {
  const factory Offer({
    required String id,
    required String merchantId,
    String? branchId,
    String? categoryId,
    required String title,
    String? description,
    @Default('percentage') String discountType,
    required double discountValue,
    @Default(0.0) double minimumOrder,
    double? maximumDiscount,
    @Default([]) List<String> productIds,
    @Default(true) bool isActive,
    @Default(false) bool isAutomatic,
    /// True when the merchant opted this offer into the weekly market
    /// (migration 756). Only automatic + opted-in offers can appear there.
    @Default(false) bool weeklyMarket,
    DateTime? startsAt,
    DateTime? expiresAt,
    required DateTime createdAt,
  }) = _Offer;

  factory Offer.fromJson(Map<String, dynamic> json) => _$OfferFromJson(json);
}

/// One priced order line, for BOGO math (Area A finding 16): the discount
/// is the price of the cheapest eligible unit, so the calculator needs
/// prices, not just product ids.
typedef PricedOrderLine = ({String productId, double unitPrice, int quantity});

/// Buy-one-get-one-free discount for [offer] over priced [lines]: the
/// cheapest eligible unit is free, capped by [Offer.maximumDiscount].
/// Pure function so it can be unit-tested without Supabase.
/// Buy-one-get-one-free needs at least TWO eligible units: a single
/// eligible unit is just a purchase, not a pair, and gets no discount.
double calculateBogoDiscount(Offer offer, List<PricedOrderLine> lines) {
  final eligible =
      lines
          .where((l) => offer.productIds.contains(l.productId))
          .expand((l) => List<double>.filled(l.quantity, l.unitPrice))
          .toList()
        ..sort();
  if (eligible.length < 2) return 0;
  var discount = eligible.first;
  if (offer.maximumDiscount != null && discount > offer.maximumDiscount!) {
    discount = offer.maximumDiscount!;
  }
  return discount;
}
