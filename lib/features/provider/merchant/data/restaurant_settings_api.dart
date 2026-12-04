import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final restaurantSettingsApiProvider = Provider<RestaurantSettingsApi>(
  (ref) => RestaurantSettingsApi(),
);

/// Merchant restaurant settings (R4-M11): today only auto-accept. The RPCs
/// resolve the caller's own merchant server-side; no merchant id travels
/// from the app, and get answers false when no row exists yet — the same
/// default create_order sees.
class RestaurantSettingsApi {
  RestaurantSettingsApi({DirectRpc? call})
    : _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params));
  final DirectRpc _call;

  Future<bool> autoAcceptOrders() async {
    final row = await _rpc('get_my_restaurant_settings', {});
    return row['auto_accept_orders'] as bool? ?? false;
  }

  Future<bool> setAutoAcceptOrders(bool value) async {
    final row = await _rpc('set_my_restaurant_settings', {
      'p_auto_accept_orders': value,
    });
    return row['auto_accept_orders'] as bool? ?? value;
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
