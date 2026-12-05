import 'package:flutter/foundation.dart';

/// One RPC call. The screen passes the Supabase client's `rpc`; tests pass a
/// recorder.
typedef MemberRpc = Future<dynamic> Function(
  String fn,
  Map<String, dynamic> params,
);

/// Everything the admin was looking at when they pressed Save, copied once,
/// before any await. Nothing here changes if the screen moves to another
/// member while the save is waiting on a dialog or the network.
@immutable
class MemberConfigSnapshot {
  MemberConfigSnapshot({
    required this.memberId,
    required this.role,
    required this.regionId,
    required Iterable<String> permissions,
  }) : permissions = List<String>.unmodifiable(permissions);

  final String memberId;
  final String role;
  final String? regionId;
  final List<String> permissions;

  /// An admin role with a region needs a stated reach (no default scope).
  bool get needsScope => role != 'customer' && regionId != null;
}

enum MemberConfigSaveOutcome {
  saved,

  /// The screen shows a different member than the snapshot was taken for.
  /// Nothing was written.
  refusedMemberChanged,

  /// The scope the admin confirmed does not belong to the region in the
  /// snapshot, or no scope was confirmed where one is needed. Nothing was
  /// written.
  refusedScopeNotBound,
}

/// Writes one member's configuration in ONE call: role, region and permission
/// set are applied together by `admin_promote_and_configure_member` in a single
/// database transaction, so a half-applied permission set cannot happen.
///
/// [shownMemberId] is the member the screen shows at the moment of the write.
/// If it is not the snapshot's member, or the confirmed region is not the
/// snapshot's region, nothing is written.
Future<MemberConfigSaveOutcome> saveMemberConfiguration({
  required MemberRpc rpc,
  required MemberConfigSnapshot snapshot,
  required String? shownMemberId,
  required String? confirmedRegionId,
  required String? confirmedScope,
}) async {
  if (shownMemberId != snapshot.memberId) {
    return MemberConfigSaveOutcome.refusedMemberChanged;
  }
  if (snapshot.needsScope &&
      (confirmedScope == null || confirmedRegionId != snapshot.regionId)) {
    return MemberConfigSaveOutcome.refusedScopeNotBound;
  }
  await rpc('admin_promote_and_configure_member', {
    'p_member_id': snapshot.memberId,
    'p_role': snapshot.role,
    'p_region_id': snapshot.regionId,
    'p_permissions': snapshot.permissions,
    if (snapshot.needsScope) 'p_scope': confirmedScope,
  });
  return MemberConfigSaveOutcome.saved;
}
