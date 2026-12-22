import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/driver/domain/entities/captain_penalty_claim.dart';

typedef CaptainClaimRpc = Future<Object?> Function(
  String name,
  Map<String, dynamic> params,
);

final captainPenaltyClaimsApiProvider = Provider<CaptainPenaltyClaimsApi>(
  (ref) => CaptainPenaltyClaimsApi(),
);

/// Captain surface of the merchant fine: `captain_my_penalty_claims
/// (p_limit)` → id, order_id, kind, amount (captain share), currency,
/// state, created_at, executed_at, decided_at, escalated_at.
class CaptainPenaltyClaimsApi {
  CaptainPenaltyClaimsApi({CaptainClaimRpc? call})
    : _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params));

  final CaptainClaimRpc _call;

  Future<List<CaptainPenaltyClaim>> myClaims({int limit = 50}) async {
    final result = await _call('captain_my_penalty_claims', {'p_limit': limit});
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((r) => CaptainPenaltyClaim.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }
}

final captainPenaltyClaimsProvider = FutureProvider<List<CaptainPenaltyClaim>>((
  ref,
) {
  final api = ref.read(captainPenaltyClaimsApiProvider);
  return api.myClaims();
});
