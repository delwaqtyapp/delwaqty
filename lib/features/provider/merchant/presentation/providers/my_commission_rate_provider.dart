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
