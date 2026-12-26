import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/presentation/providers/admin_read_response.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Customer ID-verification review inbox providers, backed by migration
/// 578. list/get are gated server-side by _can_review_applications (the
/// same gate as the work-request applications inbox); decide_id_verification
/// stays owner-only, and this page is owner-only client-side too.

/// Verification requests in one status bucket: 'pending' (default),
/// 'verified', 'rejected' or 'all'.
final idVerificationsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, status) async {
      final client = ref.watch(supabaseClientProvider);
      final res = await client.rpc(
        'list_id_verifications',
        params: {'p_status': status},
      );
      return decodeAdminRpcRows(res);
    }, retry: retryUnlessRefused);

/// One verification request with the customer fields and the ID photo path.
/// Null when the request no longer exists or the viewer may not see it.
final idVerificationDetailProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, id) async {
      final res = await Supabase.instance.client.rpc(
        'get_id_verification_detail',
        params: {'p_id': id},
      );
      if (res is List && res.isNotEmpty) {
        return Map<String, dynamic>.from(res.first as Map);
      }
      return null;
    });

/// Owner-only decision. Reject requires a reason (enforced server-side);
/// both decisions notify the customer.
Future<void> decideIdVerification(String id, bool approve, String? reason) {
  return Supabase.instance.client.rpc(
    'decide_id_verification',
    params: {
      'p_id': id,
      'p_decision': approve ? 'approve' : 'reject',
      if (reason != null) 'p_reason': reason,
    },
  );
}
