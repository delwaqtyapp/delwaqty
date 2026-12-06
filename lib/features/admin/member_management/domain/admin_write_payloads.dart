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
    this.grantedAtRaw,
    this.regionId,
    this.regionNameAr,
    this.regionNameEn,
  });

  final String permission;
  final DateTime grantedAt;

  /// The server's own timestamp string, exactly as it arrived.
  ///
  /// [grantedAt] is parsed for display and loses precision on the way: Postgres
  /// keeps microseconds, `DateTime` keeps milliseconds, and `toIso8601String`
  /// re-encodes in UTC. 917 compares the grant version for equality, so a value
  /// that went through the parser and back would fail on a grant that never
  /// changed - the owner would see APPOINTMENT_GRANT_CHANGED and could not
  /// revoke at all. The revoke carries this string untouched.
  final String? grantedAtRaw;

  final String? regionId;
  final String? regionNameAr;
  final String? regionNameEn;

  AdminAppointmentRight withRegionNames({String? nameAr, String? nameEn}) =>
      AdminAppointmentRight(
        permission: permission,
        grantedAt: grantedAt,
        grantedAtRaw: grantedAtRaw,
        regionId: regionId,
        regionNameAr: nameAr,
        regionNameEn: nameEn,
      );

  /// How this right reads to a person.
  ///
  /// A row with no region reaches every region. A row with a region id and no
  /// name is a different thing: 744 keeps no foreign key on `region_id`, so a
  /// deleted region leaves a right that is scoped to somewhere we can no longer
  /// name. Calling that "every region" would show the owner the opposite of
  /// what the row does, and the revoke that follows would remove the wrong
  /// thing in his mind.
  ///
  /// The name is chosen at render time from both names, so the label follows
  /// the interface language rather than the language the row was fetched in.
  String label(
    String language, {
    required String allRegions,
    required String unknownRegion,
  }) {
    if (regionId == null) return allRegions;
    final name = language == 'ar'
        ? (regionNameAr ?? regionNameEn)
        : (regionNameEn ?? regionNameAr);
    return name ?? unknownRegion;
  }

  static AdminAppointmentRight fromMap(Map<String, dynamic> row) =>
      AdminAppointmentRight(
        permission: row['permission'] as String,
        grantedAt: DateTime.parse(row['granted_at'] as String).toLocal(),
        grantedAtRaw: row['granted_at'] as String,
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
/// `p_denied_at` identifies the row the owner was shown, and the comparison is
/// equality, so it goes back as the string the server sent - never as a
/// re-encoded `DateTime`. A round trip through the parser keeps milliseconds
/// where Postgres keeps microseconds (and, on the web build, drops them
/// outright), so an unchanged denial would be reported as replaced and the
/// lift would fail on a record nobody touched. A denial with no original string
/// cannot be lifted, and that is a refusal rather than a reformatted guess.
Map<String, dynamic> liftDenialParams({
  required String adminId,
  required String permission,
  required String reason,
  required String deniedAtIso,
}) {
  final trimmed = reason.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(reason, 'reason', 'a lift needs a reason');
  }
  if (deniedAtIso.trim().isEmpty) {
    throw ArgumentError.value(
      deniedAtIso,
      'deniedAtIso',
      'a lift needs the server timestamp exactly as it arrived',
    );
  }
  return <String, dynamic>{
    'p_admin_id': adminId,
    'p_permission': permission,
    'p_reason': trimmed,
    'p_denied_at': deniedAtIso,
  };
}

/// True when the server answered that `revoke_appointment_right` has no such
/// signature. That is what a deployment carrying 744 without 917 answers:
/// 917 drops the 3-argument form and adds the one that names the grant, so a
/// client sending the versioned call finds no function at all.
///
/// This is a capability answer, not a failure of the request: it says the build
/// cannot take a grant back, which is why the drawer refuses to hand one out.
bool appointmentRevokePathMissing(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('pgrst202') ||
      text.contains('could not find the function') ||
      text.contains('schema cache');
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
/// The parameters `revoke_appointment_right` expects since 917.
///
/// `p_expected_granted_at` is the version of the row the confirmation was shown
/// for. Without it the server deletes whatever sits in that scope, so a revoke
/// and a re-grant in the same scope between the screen loading and the owner
/// confirming would remove the replacement instead.
///
/// It is sent as the string the server returned, never as a re-encoded
/// `DateTime`: the comparison is equality, and a round trip through the parser
/// drops the microseconds Postgres keeps, which turns a clean revoke into a
/// false APPOINTMENT_GRANT_CHANGED. A right that has no original string cannot
/// be revoked, and that is a refusal rather than a reformatted guess.
Map<String, dynamic> revokeAppointmentRightParams({
  required String adminId,
  required AdminAppointmentRight right,
}) {
  final version = right.grantedAtRaw;
  if (version == null || version.isEmpty) {
    throw ArgumentError.value(
      right.grantedAtRaw,
      'right.grantedAtRaw',
      'a revoke needs the server timestamp exactly as it arrived',
    );
  }
  return <String, dynamic>{
    'p_admin_id': adminId,
    'p_permission': right.permission,
    'p_region_id': right.regionId,
    'p_expected_granted_at': version,
  };
}
