import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/utils/row_parsing.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/coupon.dart';

final supabaseCouponDataSourceProvider = Provider<SupabaseCouponDataSource>((
  ref,
) {
  return SupabaseCouponDataSource(ref.watch(supabaseClientProvider));
});

/// True only when the server promo flag is on (725). Ships dark: while the
/// flag is false the checkout coupon fields, coupon rewards and coupon
/// campaign cards render nothing. The server re-checks the flag on every
/// coupon RPC, so this is UI only.
final promoCodesEnabledProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    final res = await ref
        .watch(supabaseClientProvider)
        .rpc('promo_codes_enabled');
    return res == true;
  } catch (_) {
    return false;
  }
});

class SupabaseCouponDataSource {
  SupabaseCouponDataSource(this._client);
  final SupabaseClient _client;

  // 617 (item 15): branch/product/category scope columns do not exist in
  // the coupons table — the server enforces merchant scope only (526
  // COUPON_WRONG_MERCHANT). No scope fields are parsed here.
  Coupon _fromRow(Map<String, dynamic> row) {
    final id = safeId(row, 'id');
    if (id == null) throw const FormatException('coupon row has no id');
    return Coupon(
      id: id,
      code: safeString(row, 'code'),
      description: row['description'] as String?,
      type: CouponType.values.firstWhere(
        (t) =>
            t.name ==
            (row['discount_type'] as String? ?? '').replaceAll('-', '_'),
        orElse: () => CouponType.percentage,
      ),
      value: safeDouble(row, 'discount_value'),
      minimumOrder: row['minimum_order'] != null
          ? safeDouble(row, 'minimum_order')
          : null,
      maximumDiscount: row['maximum_discount'] != null
          ? safeDouble(row, 'maximum_discount')
          : null,
      merchantId: row['merchant_id'] as String?,
      usageLimit: row['usage_limit'] == null
          ? null
          : safeInt(row, 'usage_limit'),
      usedCount: safeInt(row, 'used_count'),
      expiresAt: safeDateTime(row, 'expires_at'),
      isActive: row['is_active'] as bool? ?? true,
      createdAt: safeDateTime(row, 'created_at'),
    );
  }

  CouponStatus _deriveStatus(Coupon coupon) {
    if (!coupon.isActive) return CouponStatus.inactive;
    if (coupon.expiresAt != null &&
        coupon.expiresAt!.isBefore(DateTime.now())) {
      return CouponStatus.expired;
    }
    if (coupon.usageLimit != null &&
        coupon.usedCount != null &&
        coupon.usedCount! >= coupon.usageLimit!) {
      return CouponStatus.usedUp;
    }
    return CouponStatus.active;
  }

  Future<List<Coupon>> getAvailableCoupons() async {
    final data = await _client
        .from('coupons')
        .select()
        .eq('is_active', true)
        .order('created_at', ascending: false);
    return parseListSafely<Coupon>(
      data as List,
      _fromRow,
      onBadRow: (e, row) =>
          debugPrint('Skipping bad coupon row ${row['id']}: $e'),
    ).where((c) => _deriveStatus(c) == CouponStatus.active).toList();
  }

  Future<Coupon?> getCouponByCode(String code) async {
    final data = await _client
        .from('coupons')
        .select()
        .eq('code', code.toUpperCase())
        .maybeSingle();
    if (data == null) return null;
    try {
      return _fromRow(data);
    } catch (e) {
      debugPrint('Skipping bad coupon row ${data['id']}: $e');
      return null;
    }
  }

  Future<Coupon?> validateCoupon(String code, double orderTotal) async {
    final coupon = await getCouponByCode(code);
    if (coupon == null) return null;
    if (_deriveStatus(coupon) != CouponStatus.active) return null;
    if (coupon.minimumOrder != null && orderTotal < coupon.minimumOrder!) {
      return null;
    }
    return coupon;
  }

  // incrementUsage was removed (review #123): coupon usage is consumed only
  // inside the server checkout transaction (create_order -> redeem_coupon).
  // increment_coupon_usage keeps EXECUTE restricted to postgres/service_role
  // (migration 218); the app must not call it, and its raw {success: bool}
  // payload must never be consumed client-side.

  Future<List<Coupon>> getMerchantCoupons(String merchantId) async {
    final data = await _client
        .from('coupons')
        .select()
        .eq('merchant_id', merchantId)
        .order('created_at', ascending: false);
    return parseListSafely<Coupon>(
      data as List,
      _fromRow,
      onBadRow: (e, row) =>
          debugPrint('Skipping bad coupon row ${row['id']}: $e'),
    );
  }

  CouponStatus getCouponStatus(Coupon coupon) => _deriveStatus(coupon);
}
