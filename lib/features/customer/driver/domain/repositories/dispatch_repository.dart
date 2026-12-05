import 'package:delwaqty/features/customer/driver/domain/entities/driver_stats.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/driver_obligation.dart';
import 'package:delwaqty/features/customer/driver/domain/entities/receiving_account.dart';

abstract interface class DispatchRepository {
  Future<bool> getOnline(String driverId);

  Future<void> setOnline(
    String driverId,
    bool online, {
    double? lat,
    double? lng,
  });

  Future<void> updateLocation(
    String driverId,
    double lat,
    double lng, {
    double? heading,
    double? speed,
  });

  Future<DriverStats> getDashboardStats(String driverId);

  Future<DriverEarningsSummary> getEarningsSummary(String driverId);

  Future<List<DriverEarning>> getEarnings(
    String driverId, {
    int limit = 30,
    String? type,
  });

  Future<String> requestWithdrawal(
    String driverId,
    double amount, {
    String method,
  });

  /// The caller's own open obligations, soonest due first (678), plus the
  /// total open amount.
  Future<({List<DriverObligation> obligations, double totalOpen})>
  getMyObligations();

  /// Platform receiving accounts for paying an open captain debt (677).
  /// Only accounts with a payment number are returned.
  Future<List<ReceivingAccount>> getReceivingAccounts();
}
