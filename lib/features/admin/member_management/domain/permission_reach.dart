/// Where one granted admin permission applies.
///
/// `admin_permission_grants` holds one row per (admin, permission, region).
/// A NULL `region_id` means the code applies everywhere; a region means it
/// applies there and beneath it (648: the grant's own region wins over the
/// holder's scope). The panel has so far read grants through
/// `get_admin_permissions`, which returns a flat list of codes, so "ORDER_VIEW
/// for all of Egypt" and "ORDER_VIEW for one village" looked identical and a
/// revoke could not name the row it meant.
///
/// This file is the pure part of showing and editing that reach: parsing the
/// rows, grouping them, and saying exactly what a revoke call will delete. The
/// server stays the only enforcer.
library;

class PermissionReach {
  const PermissionReach({required this.permission, this.regionId});

  final String permission;

  /// The region this grant is scoped to, or NULL when it applies everywhere.
  final String? regionId;

  bool get isEverywhere => regionId == null;

  /// One row of `admin_permission_grants`. A row without a permission code is
  /// dropped: the panel cannot render or revoke what it cannot name.
  static PermissionReach? fromRow(Object? row) {
    if (row is! Map) return null;
    final permission = row['permission'];
    if (permission is! String || permission.isEmpty) return null;
    final region = row['region_id'];
    return PermissionReach(
      permission: permission,
      regionId: region is String && region.isNotEmpty ? region : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PermissionReach &&
      other.permission == permission &&
      other.regionId == regionId;

  @override
  int get hashCode => Object.hash(permission, regionId);

  @override
  String toString() =>
      'PermissionReach($permission, ${regionId ?? 'everywhere'})';
}

/// The rows the server returned, de-duplicated and in a stable order so the
/// same data always renders the same list: everywhere first, then by region.
List<PermissionReach> parseGrantRows(Iterable<Object?> rows) {
  final seen = <PermissionReach>{};
  for (final row in rows) {
    final reach = PermissionReach.fromRow(row);
    if (reach != null) seen.add(reach);
  }
  final out = seen.toList()
    ..sort((a, b) {
      if (a.permission != b.permission) {
        return a.permission.compareTo(b.permission);
      }
      if (a.regionId == b.regionId) return 0;
      if (a.regionId == null) return -1;
      if (b.regionId == null) return 1;
      return a.regionId!.compareTo(b.regionId!);
    });
  return out;
}

/// Reaches grouped by permission code, each list in [parseGrantRows] order.
Map<String, List<PermissionReach>> reachesByPermission(
  Iterable<PermissionReach> reaches,
) {
  final out = <String, List<PermissionReach>>{};
  for (final reach in reaches) {
    out.putIfAbsent(reach.permission, () => <PermissionReach>[]).add(reach);
  }
  return out;
}

/// What a revoke call actually deletes.
///
/// 610 L9: `revoke_admin_permission` deletes the rows whose `region_id` equals
/// `p_region_id`, and every row of that code when no region is given. So
/// removing the everywhere grant of a code that also has region-scoped grants
/// takes those with it, and the confirmation has to say so before it runs.
List<PermissionReach> revokedBy({
  required Iterable<PermissionReach> codeRows,
  required PermissionReach target,
}) {
  final rows = codeRows.toList();
  if (target.regionId != null) {
    return [
      for (final row in rows)
        if (row.regionId == target.regionId) row,
    ];
  }
  return rows;
}

/// True when revoking [target] removes more than the one row it names.
bool revokeRemovesMoreThanTarget({
  required Iterable<PermissionReach> codeRows,
  required PermissionReach target,
}) {
  final rows = codeRows.toList();
  return revokedBy(codeRows: rows, target: target).length > 1;
}

/// True when the rows a confirmation was built from are no longer the rows the
/// server holds for that code.
///
/// A confirmation is a snapshot of intent, not a lock. The grants can move
/// while the dialog is open - another admin, another tab, or the picker above
/// the card - and an all-Egypt revoke deletes every row of the code (610 L9).
/// Committing against a stale snapshot would delete a grant the owner never saw
/// listed, so the write path re-reads the rows and refuses when they differ.
bool reachSetChanged({
  required Iterable<PermissionReach> snapshot,
  required Iterable<PermissionReach> fresh,
}) {
  final before = snapshot.toSet();
  final now = fresh.toSet();
  return before.length != now.length || !before.containsAll(now);
}
