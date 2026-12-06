/// The parameters the admin-management write RPCs expect, in one place.
///
/// These live away from the widgets on purpose: a wrong key, a local timestamp
/// where the server compares a timestamptz, or a dropped region_id all fail
/// silently against a server that accepts what it is given. Keeping the shape
/// here makes each of those a unit test instead of a bug found in production.
library;

/// One row of 744's `admin_appointment_grants`: the right to appoint, held by
/// one admin, optionally inside one region (NULL means every region).
class AdminAppointmentRight {
  const AdminAppointmentRight({
    required this.permission,
    required this.grantedAt,
    this.regionId,
    this.regionName,
  });

  final String permission;
  final DateTime grantedAt;
  final String? regionId;
  final String? regionName;

  AdminAppointmentRight named(String? name) => AdminAppointmentRight(
    permission: permission,
    grantedAt: grantedAt,
    regionId: regionId,
    regionName: name,
  );

  static AdminAppointmentRight fromMap(Map<String, dynamic> row) =>
      AdminAppointmentRight(
        permission: row['permission'] as String,
        grantedAt: DateTime.parse(row['granted_at'] as String).toLocal(),
        regionId: row['region_id'] as String?,
      );
}

/// The parameters `owner_deny_admin_permission` expects. 876 accepts a NULL
/// reason; this does not, because a denial nobody can explain later is worse
/// than no denial.
Map<String, dynamic> denyPermissionParams({
  required String adminId,
  required String permission,
  required String reason,
}) {
  final trimmed = reason.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(reason, 'reason', 'a denial needs a reason');
  }
  return <String, dynamic>{
    'p_admin_id': adminId,
    'p_permission': permission,
    'p_reason': trimmed,
  };
}

/// The parameters `owner_lift_admin_permission_denial` expects. `denied_at` is
/// what identifies the denial being lifted (876 R7), and it goes out as UTC
/// ISO-8601: a local timestamp compared against a timestamptz is the quiet way
/// a lift clears the wrong row.
Map<String, dynamic> liftDenialParams({
  required String adminId,
  required String permission,
  required String reason,
  required DateTime deniedAt,
}) {
  final trimmed = reason.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(reason, 'reason', 'a lift needs a reason');
  }
  return <String, dynamic>{
    'p_admin_id': adminId,
    'p_permission': permission,
    'p_reason': trimmed,
    'p_denied_at': deniedAt.toUtc().toIso8601String(),
  };
}

/// The parameters `grant_appointment_right` expects. `region_id` is part of the
/// row's identity in 744: null means every region, and it must be sent as null
/// rather than dropped.
Map<String, dynamic> grantAppointmentRightParams({
  required String adminId,
  required String permission,
  required String? regionId,
}) => <String, dynamic>{
  'p_admin_id': adminId,
  'p_permission': permission,
  'p_region_id': regionId,
};

/// The parameters `revoke_appointment_right` expects: the right this row names,
/// region included. Revoking the unscoped right and the one scoped to a region
/// are different decisions, so the region comes from the row.
Map<String, dynamic> revokeAppointmentRightParams({
  required String adminId,
  required AdminAppointmentRight right,
}) => <String, dynamic>{
  'p_admin_id': adminId,
  'p_permission': right.permission,
  'p_region_id': right.regionId,
};
