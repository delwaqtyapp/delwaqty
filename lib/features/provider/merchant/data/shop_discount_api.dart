import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final shopDiscountApiProvider = Provider<ShopDiscountApi>(
  (ref) => ShopDiscountApi(),
);

/// Shop-wide discount % (P5, SPEC §3.4).
///
/// The single source of truth is the shop's set %: the merchant sets it
/// here, the server stores it (`merchants.discount_percent`, migration TBD
/// — see `migration-proposal/`), the customer sees the discounted price,
/// and the bill reflects it. The RPCs resolve the caller's own merchant
/// server-side (`resolve_my_merchant`); no merchant id travels from the
/// app. Until the migration lands the RPCs do not exist and every call
/// throws — the settings page surfaces that as an error with retry, and
/// the visual PR merges only after the migration PR.
class ShopDiscountApi {
  ShopDiscountApi({DirectRpc? call})
    : _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params));
  final DirectRpc _call;

  /// The shop's current discount percent, or null when no discount is set.
  Future<double?> currentDiscountPercent() async {
    final row = await _rpc('get_my_shop_discount', {});
    final value = row['discount_percent'];
    if (value == null) return null;
    return (value as num).toDouble();
  }

  /// Sets the shop discount percent (0 < [percent] <= 100; the server
  /// CHECK enforces the range). Returns the stored percent.
  Future<double> setDiscountPercent(double percent) async {
    if (percent <= 0 || percent > 100) {
      throw ArgumentError.value(
        percent,
        'percent',
        'Discount percent must be between 0 and 100',
      );
    }
    final row = await _rpc('set_my_shop_discount', {
      'p_discount_percent': percent,
    });
    return (row['discount_percent'] as num).toDouble();
  }

  /// Clears the shop discount (stores NULL): the discount and its banner
  /// claim both go away.
  Future<void> clearDiscount() async {
    await _rpc('set_my_shop_discount', {'p_discount_percent': null});
  }

  Future<Map<String, dynamic>> _rpc(
    String name,
    Map<String, dynamic> params,
  ) async {
    final value = await _call(name, params);
    if (value is! Map) throw StateError('INVALID_RESPONSE');
    final row = Map<String, dynamic>.from(value);
    if (row['ok'] != true) {
      throw StateError(row['code'] as String? ?? 'UNKNOWN');
    }
    return row;
  }
}
