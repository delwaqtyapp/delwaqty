import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/presentation/providers/admin_read_response.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Work-request (application) inbox providers, backed by migration 555.
///
/// list/get/detail are gated server-side by _can_review_applications:
/// the owner, or an admin holding MEMBER_MODERATE for the request's
/// region. decide_work_request stays owner-only.

/// Applications in one status bucket: 'pending' (default), 'approved',
/// 'rejected' or 'all'.
final workRequestsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, status) async {
      final client = ref.watch(supabaseClientProvider);
      final res = await client.rpc(
        'list_work_requests',
        params: {'p_status': status},
      );
      return decodeAdminRpcRows(res);
    }, retry: retryUnlessRefused);

/// One application with every submitted field and every document path.
/// Null when the request no longer exists or the viewer may not see it.
final workRequestDetailProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, id) async {
      final res = await Supabase.instance.client.rpc(
        'get_work_request_detail',
        params: {'p_id': id},
      );
      if (res is List && res.isNotEmpty) {
        return Map<String, dynamic>.from(res.first as Map);
      }
      return null;
    });

/// Live pending counts per account_type (merchant/provider/driver/
/// area_admin). Re-polled every 20 s while watched; the push notification
/// covers the instant case.
final pendingWorkRequestCountsProvider =
    StreamProvider.autoDispose<Map<String, int>>((ref) async* {
      var last = const <String, int>{};
      while (true) {
        try {
          final res = await Supabase.instance.client.rpc(
            'pending_work_request_counts',
          );
          final map = <String, int>{};
          if (res is List) {
            for (final row in res.whereType<Map>()) {
              final type = row['account_type']?.toString();
              if (type == null || type.isEmpty) continue;
              map[type] = (row['pending'] as num?)?.toInt() ?? 0;
            }
          }
          last = map;
        } catch (_) {
          // Keep the last good counts: one failed poll must not kill the
          // stream (and with it every badge).
        }
        yield last;
        await Future<void>.delayed(const Duration(seconds: 20));
      }
    });

/// Total pending across all types, for badges.
final pendingWorkRequestTotalProvider = Provider.autoDispose<int>((ref) {
  final counts = ref.watch(pendingWorkRequestCountsProvider).asData?.value;
  if (counts == null) return 0;
  return counts.values.fold(0, (sum, n) => sum + n);
});
