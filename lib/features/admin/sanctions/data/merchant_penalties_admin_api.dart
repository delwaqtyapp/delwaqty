import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/admin/sanctions/domain/entities/admin_merchant_penalty.dart';

typedef AdminPenaltyRpc = Future<Object?> Function(
  String name,
  Map<String, dynamic> params,
);

final merchantPenaltiesAdminApiProvider = Provider<MerchantPenaltiesAdminApi>(
  (ref) => MerchantPenaltiesAdminApi(),
);

/// Admin surface of the captain-arrival cancellation fine.
///
/// Contracts (server lane, same PR):
/// - `admin_list_merchant_penalties(p_state, p_limit)` → review rows.
/// - `admin_decide_merchant_penalty(p_penalty_id, p_decision, p_note)`
///   with `p_decision` in {'accept', 'reject'} → jsonb {ok, code}.
/// - `admin_set_penalty_ack_timeout(p_hours)` → jsonb {ok, code, hours}.
/// - Current timeout: `platform_settings.penalty_ack_timeout_hours`.
class MerchantPenaltiesAdminApi {
  MerchantPenaltiesAdminApi({
    AdminPenaltyRpc? call,
    Future<int?> Function()? readAckTimeoutHours,
  }) : _call =
           call ??
           ((name, params) =>
               Supabase.instance.client.rpc(name, params: params)),
       _readAckTimeoutHours = readAckTimeoutHours ?? _readFromSettings;

  final AdminPenaltyRpc _call;
  final Future<int?> Function() _readAckTimeoutHours;

  static Future<int?> _readFromSettings() async {
    final row = await Supabase.instance.client
        .from('platform_settings')
        .select('penalty_ack_timeout_hours')
        .eq('id', 'default')
        .maybeSingle();
    return (row?['penalty_ack_timeout_hours'] as num?)?.toInt();
  }

  Future<List<AdminMerchantPenalty>> listPenalties({
    String? state,
    int limit = 50,
  }) async {
    final result = await _call('admin_list_merchant_penalties', {
      // Server contract (1384): 'review' reads disputed + escalated
      // together; a null p_state would match no state at all.
      'p_state': state ?? 'review',
      'p_limit': limit,
    });
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((r) => AdminMerchantPenalty.fromJson(Map<String, dynamic>.from(r)))
        .toList(growable: false);
  }

  /// Returns the server machine code (`EXECUTED`/`REJECTED` on a recorded
  /// decision, `NOT_DISPUTED`/`ALREADY_DECIDED`/... on a refusal).
  Future<String> decide(
    String penaltyId, {
    required String decision,
    String? note,
  }) async {
    final result = await _call('admin_decide_merchant_penalty', {
      'p_penalty_id': penaltyId,
      'p_decision': decision,
      'p_note': note,
    });
    if (result is Map) {
      return result['code'] as String? ??
          (result['ok'] == true ? 'OK' : 'UNKNOWN');
    }
    return 'INVALID_RESPONSE';
  }

  Future<int?> ackTimeoutHours() => _readAckTimeoutHours();

  /// Returns the hours the server stored, or null when refused.
  Future<int?> setAckTimeoutHours(int hours) async {
    final result = await _call('admin_set_penalty_ack_timeout', {
      'p_hours': hours,
    });
    if (result is Map && result['ok'] == true) {
      return (result['hours'] as num?)?.toInt() ?? hours;
    }
    return null;
  }
}
