import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// The signed-in merchant's or driver's live commission rate (percent), read
/// from the same source settlement uses (my_commission_rate, migration 590).
/// Null while loading, when the rate is not available yet (the function is
/// not deployed, no store/driver row) or on any error: screens then fall back
/// to text that names no number.
final myCommissionRateProvider = FutureProvider.autoDispose
    .family<double?, String>((ref, accountType) async {
      try {
        final res = await ref
            .watch(supabaseClientProvider)
            .rpc('my_commission_rate', params: {'p_account_type': accountType});
        if (res is! Map) return null;
        final rate = res['rate'];
        return rate is num ? rate.toDouble() : null;
      } catch (_) {
        return null;
      }
    });

/// "3", "7.5": no trailing zeros.
String formatRatePercent(double rate) {
  final s = rate.toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// What a merchant receives for [price] at [rate] percent.
double netAfterCommission(double price, double rate) =>
    (price * (100 - rate) / 100 * 100).roundToDouble() / 100;

/// What was deducted on one of the merchant's own settled orders
/// (my_order_commission): gross goods, rate, commission and net. Null when the
/// order is not settled yet, the function is not deployed, or on any error.
class OrderCommission {
  const OrderCommission({
    required this.gross,
    required this.rate,
    required this.commission,
    required this.net,
  });
  final double gross;
  final double rate;
  final double commission;
  final double net;
}

final myOrderCommissionProvider = FutureProvider.autoDispose
    .family<OrderCommission?, String>((ref, orderId) async {
      try {
        final res = await ref
            .watch(supabaseClientProvider)
            .rpc('my_order_commission', params: {'p_order_id': orderId});
        if (res is! List) return null;
        for (final row in res) {
          if (row is Map && row['role'] == 'merchant') {
            double n(Object? v) => v is num ? v.toDouble() : 0;
            return OrderCommission(
              gross: n(row['gross']),
              rate: n(row['rate']),
              commission: n(row['commission']),
              net: n(row['net']),
            );
          }
        }
        return null;
      } catch (_) {
        return null;
      }
    });
