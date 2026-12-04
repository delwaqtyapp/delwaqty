import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';

abstract class AdminRepository {
  Future<AdminDashboardMetrics> getDashboardMetrics();
  Future<List<RevenueData>> getRevenueChart({required int days});
  Future<List<DriverModel>> getActiveDrivers();
  Future<List<DriverModel>> getAllDrivers({
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  });
  Future<void> verifyDriver({
    required String driverId,
    required bool isVerified,
  });
  Future<void> updateDriverStatus({
    required String driverId,
    required bool isActive,
  });
  Future<List<DeliveryModel>> getRecentDeliveries({
    int limit = 20,
    String? serviceType,
  });
  Future<List<Map<String, dynamic>>> getPeakHours();
  Future<List<Map<String, dynamic>>> getTopMerchants({int limit = 10});
  Future<List<Map<String, dynamic>>> getDriverPerformance({int limit = 10});
  Future<List<AdminActivityLog>> getRecentActivity({
    int limit = 20,
    int offset = 0,
    String? search,
  });
  Future<List<AdminUser>> getUsers({String? search});
  Future<void> deleteUser(String userId);
  Future<List<Map<String, dynamic>>> getMerchants({
    String? search,
    String? status,
  });
  Future<void> updateMerchantStatus(String merchantId, String status);
  Future<List<Map<String, dynamic>>> getMerchantProducts(String merchantId);
  Future<List<Map<String, dynamic>>> getRecentMerchantReviews({int limit = 50});
  Future<List<Map<String, dynamic>>> getRecentServiceReviews({int limit = 50});
  Future<bool> deleteMerchantReview(String reviewId);
  Future<bool> deleteServiceReview(String reviewId);
  Future<bool> deleteProduct(String productId);
  Future<bool> upsertProduct(Map<String, dynamic> product);
  Future<bool> deleteMerchant(String merchantId);
  Future<List<Map<String, dynamic>>> getOrders({
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  });
  Future<Map<String, dynamic>> updateOrderStatus(String orderId, String status);
  Future<Map<String, dynamic>> getSettings();
  Future<void> updateSettings(Map<String, dynamic> settings);

  /// 672: the platform-wide default delivery reach. Goes through
  /// admin_set_default_delivery_radius, which requires SETTINGS_EDIT plus
  /// owner or country-level scope, so this is not part of updateSettings.
  Future<void> setDefaultDeliveryRadius(double km);
  Future<List<Map<String, dynamic>>> getRides({
    String? status,
    int limit = 50,
    int offset = 0,
  });
  Future<List<Map<String, dynamic>>> getDeliveries({
    String? status,
    int limit = 50,
    int offset = 0,
  });

  /// Returns the admin_update_delivery_status RPC result ({ok, code,
  /// status}); the RPC owns authorization, the transition chain and audit.
  Future<Map<String, dynamic>> updateDeliveryStatus(
    String deliveryId,
    String status, {
    String? reason,
  });

  /// Returns the admin_assign_order_driver RPC result ({ok, code,
  /// dispatch_status, ride_id}); the RPC owns authorization, region
  /// scope, the driver gates and audit.
  Future<Map<String, dynamic>> assignOrderDriver(
    String orderId,
    String driverId,
  );

  /// Orders waiting for a captain: dispatch_status PENDING_DISPATCH,
  /// no driver yet, not delivered/cancelled, oldest first.
  Future<List<Map<String, dynamic>>> getUndispatchedOrders();
  Future<Map<String, dynamic>> getAnalytics({DateTime? from, DateTime? to});
  Future<List<VerificationRequest>> getVerificationRequests();

  /// Documents uploaded by the user for verification review.
  Future<VerificationDocuments> getVerificationDocuments(String userId);
  Future<void> approveVerification(String userId);
  Future<void> rejectVerification(String userId, {required String reason});
}
