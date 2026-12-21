import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/provider/financial/domain/entities/merchant_penalty.dart';

typedef MerchantPenaltyRpc = Future<Object?> Function(
  String name,
  Map<String, dynamic> params,
);

final merchantPenaltiesApiProvider = Provider<MerchantPenaltiesApi>(
  (ref) => MerchantPenaltiesApi(),
);

/// Merchant surface of the captain-arrival cancellation fine.
///
/// Contracts (server lane, same PR):
/// - `merchant_my_penalties(p_limit)` → rows for [MerchantPenalty].
/// - `merchant_ack_merchant_penalty(p_penalty_id)` → jsonb {ok, code}.
/// - `merchant_object_merchant_penalty(p_penalty_id, p_note)` → jsonb.
class MerchantPenaltiesApi {
  MerchantPenaltiesApi({MerchantPenaltyRpc? call})
    : _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params));

  final MerchantPenaltyRpc _call;

  Future<List<MerchantPenalty>> myPenalties({int limit = 50}) async {
    final result = await _call('merchant_my_penalties', {'p_limit': limit});
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((r) => MerchantPenalty.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  Future<MerchantPenaltyActionResult> acknowledge(String penaltyId) async {
    final result = await _call('merchant_ack_merchant_penalty', {
      'p_penalty_id': penaltyId,
    });
    return MerchantPenaltyActionResult.fromJson(result);
  }

  Future<MerchantPenaltyActionResult> object(
    String penaltyId, {
    required String note,
  }) async {
    final result = await _call('merchant_object_merchant_penalty', {
      'p_penalty_id': penaltyId,
      'p_note': note,
    });
    return MerchantPenaltyActionResult.fromJson(result);
  }
}
