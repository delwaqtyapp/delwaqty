import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/core/net/read_timeout.dart';
import 'package:delwaqty/data/datasources/remote/supabase_coupon_data_source.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/coupon.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/coupon_repository.dart';

class CouponRepositoryImpl implements CouponRepository {
  CouponRepositoryImpl(this._dataSource);
  final SupabaseCouponDataSource _dataSource;

  @override
  Future<List<Coupon>> getAvailableCoupons() async {
    try {
      return await _dataSource.getAvailableCoupons().withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<Coupon?> getCouponByCode(String code) async {
    try {
      return await _dataSource.getCouponByCode(code).withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<Coupon?> validateCoupon(String code, double orderTotal) async {
    try {
      return await _dataSource
          .validateCoupon(code, orderTotal)
          .withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<Coupon> applyCoupon(String code, double orderTotal) async {
    try {
      // Validate/display only (review #123): usage consumption belongs ONLY
      // in the server checkout transaction (create_order -> redeem_coupon,
      // atomic since migration 415). The pre-checkout increment_coupon_usage
      // call consumed usage before any order existed and double-counted with
      // the server-side redemption.
      final coupon = await _dataSource
          .validateCoupon(code, orderTotal)
          .withCustomerReadTimeout();
      if (coupon == null) {
        throw const ServerException(message: 'Invalid or expired coupon');
      }
      return coupon;
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<List<Coupon>> getMerchantCoupons(String merchantId) async {
    try {
      return await _dataSource
          .getMerchantCoupons(merchantId)
          .withCustomerReadTimeout();
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<CouponStatus> getCouponStatus(String code) async {
    try {
      // The status itself is derived locally from the coupon this method has
      // already read; only the read above touches the network, so only it
      // carries the bound.
      final coupon = await _dataSource
          .getCouponByCode(code)
          .withCustomerReadTimeout();
      if (coupon == null)
        throw const ServerException(message: 'Coupon not found');
      return _dataSource.getCouponStatus(coupon);
    } on TimeoutException {
      rethrow;
    } catch (e) {
      throw ServerException(message: e.toString());
    }
  }
}
