import 'package:supabase_flutter/supabase_flutter.dart';

/// The one call shape for `assign_admin_role`.
///
/// 1414 makes a region mandatory for promotion: the RPC gained `p_region_id`,
/// and its create branch refuses with REGION_REQUIRED when that is null. The
/// three admin screens that promote a member each built their own parameter
/// map, so the region reached the server from one of them and not the other
/// two - and after 1414 those two would have failed at the create step, which
/// is the step that matters, with a refusal nobody had mapped to a sentence.
///
/// One function means the next screen cannot omit the region by accident, and
/// the test that proves the parameter is sent has one thing to prove.
///
/// The key is always sent, even when the value is null. An omitted parameter
/// and an explicit null both resolve to the same function, but only the
/// explicit null says in the code that the caller knew about the region and
/// did not have one - which is the case the server refuses on purpose.
Future<void> assignAdminRole(
  SupabaseClient client, {
  required String email,
  required String role,
  String? regionId,
}) async {
  await client.rpc(
    'assign_admin_role',
    params: {'p_email': email, 'p_role': role, 'p_region_id': regionId},
  );
}
