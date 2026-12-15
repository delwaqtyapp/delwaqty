import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';

/// The shop-type request queue's two server doors. The server is
/// the authority on every rule; this layer only carries the call
/// and decodes the answer.
abstract interface class ShopTypeRequestsRepository {
  /// One page of the queue in [status] ('pending', 'approved' or
  /// 'rejected'), oldest first — the server orders by created_at
  /// ascending, a FIFO queue — [limit] rows from [offset].
  Future<List<ShopTypeRequest>> list({
    required String status,
    int limit = 50,
    int offset = 0,
  });

  /// Decides one request. Approval requires [type] to pass the
  /// server's cashier-type check; rejection ignores it. [note] is
  /// the optional review note stored on the row.
  Future<ShopTypeDecisionResult> decide({
    required String requestId,
    required bool approve,
    String? type,
    String? note,
  });
}

class SupabaseShopTypeRequestsRepository implements ShopTypeRequestsRepository {
  SupabaseShopTypeRequestsRepository([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  @override
  Future<List<ShopTypeRequest>> list({
    required String status,
    int limit = 50,
    int offset = 0,
  }) async {
    final res = await _client.rpc(
      'admin_list_shop_type_requests',
      params: {'p_status': status, 'p_limit': limit, 'p_offset': offset},
    );
    if (res is List) {
      return res
          .whereType<Map>()
          .map(
            (row) => ShopTypeRequest.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList();
    }
    return const [];
  }

  @override
  Future<ShopTypeDecisionResult> decide({
    required String requestId,
    required bool approve,
    String? type,
    String? note,
  }) async {
    final res = await _client.rpc(
      'admin_decide_shop_type_request',
      params: {
        'p_request_id': requestId,
        'p_approve': approve,
        'p_type': type,
        'p_note': note,
      },
    );
    return ShopTypeDecisionResult.fromJson(
      Map<String, dynamic>.from(res as Map),
    );
  }
}
