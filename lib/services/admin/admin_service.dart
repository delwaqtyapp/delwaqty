import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/data/repositories/admin_repository.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/features/admin/domain/entities/merchant_status_refusal.dart';

/// Thrown by AdminService read methods when the load fails. Callers must
/// show an error state: returning an empty list / empty map here used to
/// render a plausible-looking "no data" screen and hide real outages (F33).
/// Write methods still return false / a result object on failure, because
/// their callers already show a failure snackbar for that.
class AdminServiceException implements Exception {
  const AdminServiceException(this.message);
  final String message;
  @override
  String toString() => 'AdminServiceException: $message';
}

class AdminService {
  AdminService(this._repository);

  final AdminRepository _repository;

  // ─── Dashboard ────────────────────────────────────────────

  Future<AdminDashboardMetrics> getDashboardMetrics() async {
    // Deliberately NOT swallowing: returning an all-zero metrics object
    // made the analytics page render a confident "EGP 0.00" revenue
    // figure whenever the RPC failed, hiding a real outage.
    return _repository.getDashboardMetrics();
  }

  Future<List<AdminActivityLog>> getRecentActivity({
    int limit = 20,
    int offset = 0,
    String? search,
  }) async {
    try {
      return await _repository.getRecentActivity(
        limit: limit,
        offset: offset,
        search: search,
      );
    } catch (e) {
      debugPrint('AdminService.getRecentActivity error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  // ─── Users ────────────────────────────────────────────────

  Future<List<AdminUser>> getUsers({String? search}) async {
    try {
      return await _repository.getUsers(search: search);
    } catch (e) {
      debugPrint('AdminService.getUsers error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<bool> get isOwner async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return false;
    try {
      final res = await Supabase.instance.client
          .from('users')
          .select('role')
          .eq('id', uid)
          .maybeSingle();
      return (res?['role'] as String?) == 'owner';
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteUser(String userId, {String? reason}) async {
    try {
      if (await isOwner) {
        await _repository.deleteUser(userId);
        return true;
      }

      return false;
    } catch (e) {
      debugPrint('AdminService.deleteUser error: $e');
      return false;
    }
  }

  // ─── Merchants ────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getMerchants({
    String? search,
    String? status,
  }) async {
    try {
      return await _repository.getMerchants(search: search, status: status);
    } catch (e) {
      debugPrint('AdminService.getMerchants error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  /// Null when the server accepted the change, otherwise the refusal it
  /// raised. This used to answer false for every failure, which made five
  /// different causes indistinguishable one layer above.
  Future<MerchantStatusRefusal?> updateMerchantStatus(
    String merchantId,
    String status,
  ) async {
    try {
      await _repository.updateMerchantStatus(merchantId, status);
      return null;
    } on AdminException catch (e) {
      debugPrint('AdminService.updateMerchantStatus error: $e');
      return MerchantStatusRefusal.fromFailure(e.message, code: e.code);
    } catch (e) {
      debugPrint('AdminService.updateMerchantStatus error: $e');
      return MerchantStatusRefusal.fromFailure(e.toString());
    }
  }

  // ─── Content moderation (owner-only) ─────────────────────

  Future<List<Map<String, dynamic>>> getMerchantProducts(
    String merchantId,
  ) async {
    try {
      return await _repository.getMerchantProducts(merchantId);
    } catch (e) {
      debugPrint('AdminService.getMerchantProducts error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<List<Map<String, dynamic>>> getRecentMerchantReviews({
    int limit = 50,
  }) async {
    try {
      return await _repository.getRecentMerchantReviews(limit: limit);
    } catch (e) {
      debugPrint('AdminService.getRecentMerchantReviews error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<List<Map<String, dynamic>>> getRecentServiceReviews({
    int limit = 50,
  }) async {
    try {
      return await _repository.getRecentServiceReviews(limit: limit);
    } catch (e) {
      debugPrint('AdminService.getRecentServiceReviews error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<bool> deleteMerchantReview(String reviewId) async {
    if (!await isOwner) return false;
    try {
      return await _repository.deleteMerchantReview(reviewId);
    } catch (e) {
      debugPrint('AdminService.deleteMerchantReview error: $e');
      return false;
    }
  }

  Future<bool> deleteServiceReview(String reviewId) async {
    if (!await isOwner) return false;
    try {
      return await _repository.deleteServiceReview(reviewId);
    } catch (e) {
      debugPrint('AdminService.deleteServiceReview error: $e');
      return false;
    }
  }

  Future<bool> deleteProduct(String productId) async {
    if (!await isOwner) return false;
    try {
      return await _repository.deleteProduct(productId);
    } catch (e) {
      debugPrint('AdminService.deleteProduct error: $e');
      return false;
    }
  }

  Future<bool> upsertProduct(Map<String, dynamic> product) async {
    if (!await isOwner) return false;
    try {
      return await _repository.upsertProduct(product);
    } catch (e) {
      debugPrint('AdminService.upsertProduct error: $e');
      return false;
    }
  }

  Future<bool> deleteMerchant(String merchantId) async {
    if (!await isOwner) return false;
    try {
      return await _repository.deleteMerchant(merchantId);
    } catch (e) {
      debugPrint('AdminService.deleteMerchant error: $e');
      return false;
    }
  }

  // 726: demo-shop removal tool. Owner-gated here too; the server re-checks.
  Future<Map<String, dynamic>> setMerchantDemo(
    String merchantId,
    bool isDemo,
  ) async {
    if (!await isOwner) return {'ok': false, 'code': 'FORBIDDEN'};
    try {
      return await _repository.setMerchantDemo(merchantId, isDemo);
    } catch (e) {
      debugPrint('AdminService.setMerchantDemo error: $e');
      return {'ok': false, 'code': 'REQUEST_FAILED'};
    }
  }

  Future<Map<String, dynamic>> purgeDemoMerchant(
    String merchantId,
    String confirmName,
  ) async {
    if (!await isOwner) return {'ok': false, 'code': 'FORBIDDEN'};
    try {
      return await _repository.purgeDemoMerchant(merchantId, confirmName);
    } catch (e) {
      debugPrint('AdminService.purgeDemoMerchant error: $e');
      return {'ok': false, 'code': 'REQUEST_FAILED'};
    }
  }

  // ─── Orders ───────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getOrders({
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      return await _repository.getOrders(
        search: search,
        status: status,
        limit: limit,
        offset: offset,
      );
    } catch (e) {
      debugPrint('AdminService.getOrders error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  /// Never throws. ok is true only when the RPC says so; otherwise [code]
  /// is the RPC code (or ERROR when the call itself failed).
  Future<OrderStatusResult> updateOrderStatus(
    String orderId,
    String status,
  ) async {
    try {
      final res = await _repository.updateOrderStatus(orderId, status);
      return OrderStatusResult.fromRpc(res);
    } catch (e) {
      debugPrint('AdminService.updateOrderStatus error: $e');
      return const OrderStatusResult(ok: false, code: 'ERROR');
    }
  }

  // ─── Settings ─────────────────────────────────────────────

  Future<Map<String, dynamic>> getSettings() async {
    try {
      return await _repository.getSettings();
    } catch (e) {
      debugPrint('AdminService.getSettings error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<bool> updateSettings(Map<String, dynamic> settings) async {
    try {
      await _repository.updateSettings(settings);
      return true;
    } catch (e) {
      debugPrint('AdminService.updateSettings error: $e');
      return false;
    }
  }

  /// 672: the platform-wide default delivery radius. Separate from
  /// updateSettings because it is permission-gated (SETTINGS_EDIT) and goes
  /// through its own RPC.
  Future<bool> setDefaultDeliveryRadius(double km) async {
    try {
      await _repository.setDefaultDeliveryRadius(km);
      return true;
    } catch (e) {
      debugPrint('AdminService.setDefaultDeliveryRadius error: $e');
      return false;
    }
  }

  // ─── Drivers ──────────────────────────────────────────────

  Future<List<DriverModel>> getActiveDrivers() async {
    try {
      return await _repository.getActiveDrivers();
    } catch (e) {
      debugPrint('AdminService.getActiveDrivers error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<List<DriverModel>> getAllDrivers({
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      return await _repository.getAllDrivers(
        search: search,
        status: status,
        limit: limit,
        offset: offset,
      );
    } catch (e) {
      debugPrint('AdminService.getAllDrivers error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<bool> verifyDriver({
    required String driverId,
    required bool isVerified,
  }) async {
    try {
      await _repository.verifyDriver(
        driverId: driverId,
        isVerified: isVerified,
      );
      return true;
    } catch (e) {
      debugPrint('AdminService.verifyDriver error: $e');
      return false;
    }
  }

  Future<bool> updateDriverOnlineStatus({
    required String driverId,
    required bool isActive,
  }) async {
    try {
      await _repository.updateDriverStatus(
        driverId: driverId,
        isActive: isActive,
      );
      return true;
    } catch (e) {
      debugPrint('AdminService.updateDriverOnlineStatus error: $e');
      return false;
    }
  }

  // ─── Deliveries ───────────────────────────────────────────

  Future<List<DeliveryModel>> getRecentDeliveries({String? serviceType}) async {
    try {
      return await _repository.getRecentDeliveries(serviceType: serviceType);
    } catch (e) {
      debugPrint('AdminService.getRecentDeliveries error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  /// Never throws. ok is true only when the RPC says so; otherwise [code]
  /// is the RPC code (or ERROR when the call itself failed).
  Future<DeliveryStatusResult> updateDeliveryStatus(
    String deliveryId,
    String status, {
    String? reason,
  }) async {
    try {
      final res = await _repository.updateDeliveryStatus(
        deliveryId,
        status,
        reason: reason,
      );
      return DeliveryStatusResult.fromRpc(res);
    } catch (e) {
      debugPrint('AdminService.updateDeliveryStatus error: $e');
      return const DeliveryStatusResult(ok: false, code: 'ERROR');
    }
  }

  // ─── Revenue & Analytics ──────────────────────────────────

  Future<List<RevenueData>> getRevenueChart({required int days}) async {
    try {
      return await _repository.getRevenueChart(days: days);
    } catch (e) {
      debugPrint('AdminService.getRevenueChart error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<List<Map<String, dynamic>>> getPeakHours() async {
    try {
      return await _repository.getPeakHours();
    } catch (e) {
      debugPrint('AdminService.getPeakHours error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<List<Map<String, dynamic>>> getTopMerchants({int limit = 10}) async {
    try {
      return await _repository.getTopMerchants(limit: limit);
    } catch (e) {
      debugPrint('AdminService.getTopMerchants error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<List<Map<String, dynamic>>> getDriverPerformance({
    int limit = 10,
  }) async {
    try {
      return await _repository.getDriverPerformance(limit: limit);
    } catch (e) {
      debugPrint('AdminService.getDriverPerformance error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<Map<String, dynamic>> getAnalytics({
    DateTime? from,
    DateTime? to,
  }) async {
    try {
      return await _repository.getAnalytics(from: from, to: to);
    } catch (e) {
      debugPrint('AdminService.getAnalytics error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  // ─── Account Verification ────────────────────────────────

  Future<List<VerificationRequest>> getVerificationRequests() async {
    try {
      return await _repository.getVerificationRequests();
    } catch (e) {
      debugPrint('AdminService.getVerificationRequests error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<VerificationDocuments> getVerificationDocuments(String userId) async {
    try {
      return await _repository.getVerificationDocuments(userId);
    } catch (e) {
      debugPrint('AdminService.getVerificationDocuments error: $e');
      throw AdminServiceException(e.toString());
    }
  }

  Future<bool> approveVerification(String userId) async {
    try {
      await _repository.approveVerification(userId);
      return true;
    } catch (e) {
      debugPrint('AdminService.approveVerification error: $e');
      return false;
    }
  }

  Future<bool> rejectVerification(
    String userId, {
    required String reason,
  }) async {
    try {
      await _repository.rejectVerification(userId, reason: reason);
      return true;
    } catch (e) {
      debugPrint('AdminService.rejectVerification error: $e');
      return false;
    }
  }
}

/// Outcome of the admin_update_delivery_status RPC (602). Same shape as
/// the order result: {ok, code, status}.
typedef DeliveryStatusResult = OrderStatusResult;

/// Outcome of the update_order_status RPC.
class OrderStatusResult {
  const OrderStatusResult({required this.ok, required this.code});

  factory OrderStatusResult.fromRpc(Map<String, dynamic> res) {
    final ok = res['ok'] == true;
    final raw = res['code'] ?? res['reason'];
    return OrderStatusResult(
      ok: ok,
      code: raw is String ? raw : (ok ? 'OK' : 'ERROR'),
    );
  }

  final bool ok;
  final String code;
}
