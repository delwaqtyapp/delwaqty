/// The rows of the admin roles matrix, as the server actually answers them.
///
/// `get_permission_matrix` (651) returns three lists: every valid code, the
/// default set, and the owner-only set. Since 875 the default set is the
/// default for **the caller's own level** - a village admin defaults to
/// `ORDER_VIEW` alone, a center admin to the center set, a governorate and a
/// country admin to the operating set - so a matrix that prints it under a bare
/// "Admin" heading states something untrue: it reads as "every admin has this".
/// `get_admin_permissions` (651, extended by 876) answers for one admin, so the
/// page can also say what the person reading it actually holds.
///
/// This file is the pure part: it turns the two answers into rows, and keeps
/// the four facts apart instead of collapsing them into one column.
library;

class PermissionMatrixRow {
  const PermissionMatrixRow({
    required this.permission,
    required this.ownerOnly,
    required this.defaultForViewerLevel,
    required this.heldByViewer,
  });

  final String permission;

  /// Only the owner may hold this code at all (554/603).
  final bool ownerOnly;

  /// Part of the default set for the level of the admin reading the matrix.
  /// A different level has a different default, which is why the column says
  /// whose default it is.
  final bool defaultForViewerLevel;

  /// In the reader's own effective set right now.
  final bool heldByViewer;

  @override
  bool operator ==(Object other) =>
      other is PermissionMatrixRow &&
      other.permission == permission &&
      other.ownerOnly == ownerOnly &&
      other.defaultForViewerLevel == defaultForViewerLevel &&
      other.heldByViewer == heldByViewer;

  @override
  int get hashCode =>
      Object.hash(permission, ownerOnly, defaultForViewerLevel, heldByViewer);

  @override
  String toString() =>
      'PermissionMatrixRow($permission, ownerOnly: $ownerOnly, '
      'defaultForViewerLevel: $defaultForViewerLevel, '
      'heldByViewer: $heldByViewer)';
}

/// One row per valid code, in code order so the table does not move between
/// loads. Codes that appear in the default or held lists but not in the
/// vocabulary are dropped: the server would refuse them, so printing them
/// would be the same lie in the other direction.
List<PermissionMatrixRow> buildPermissionMatrixRows({
  required Iterable<String> all,
  required Iterable<String> defaults,
  required Iterable<String> ownerOnly,
  required Iterable<String> held,
}) {
  final codes = all.toSet().toList()..sort();
  final defaultSet = defaults.toSet();
  final ownerOnlySet = ownerOnly.toSet();
  final heldSet = held.toSet();
  return [
    for (final code in codes)
      PermissionMatrixRow(
        permission: code,
        ownerOnly: ownerOnlySet.contains(code),
        defaultForViewerLevel: defaultSet.contains(code),
        heldByViewer: heldSet.contains(code),
      ),
  ];
}
