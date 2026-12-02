import 'package:freezed_annotation/freezed_annotation.dart';

part 'coupon.freezed.dart';
part 'coupon.g.dart';

enum CouponType {
  @JsonValue('percentage')
  percentage,
  @JsonValue('fixed')
  fixed,
  @JsonValue('free_delivery')
  freeDelivery,
}

enum CouponStatus {
  @JsonValue('active')
  active,
  @JsonValue('expired')
  expired,
  @JsonValue('used_up')
  usedUp,
  @JsonValue('inactive')
  inactive,
}

@freezed
abstract class Coupon with _$Coupon {
  const factory Coupon({
    required String id,
    required String code,
    String? description,
    required CouponType type,
    required double value,
    double? minimumOrder,
    double? maximumDiscount,
    String? merchantId,
    // NOTE (617): branch/product/category scope columns do not exist in
    // the coupons table and the server enforces merchant scope only (526
    // COUPON_WRONG_MERCHANT). These dead fields were removed; adding real
    // scope is a schema feature, not a client fix.
    int? usageLimit,
    int? usedCount,
    DateTime? expiresAt,
    @Default(true) bool isActive,
    DateTime? createdAt,
  }) = _Coupon;

  factory Coupon.fromJson(Map<String, dynamic> json) => _$CouponFromJson(json);
}
