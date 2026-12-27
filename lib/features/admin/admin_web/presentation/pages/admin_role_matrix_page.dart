import 'package:delwaqty/features/admin/domain/admin_rpc_rows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/features/admin/admin_web/domain/permission_matrix_rows.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// What the server says about permissions (get_permission_matrix, 651):
/// every valid code, the default set for the caller's level, and the
/// owner-only codes. The client keeps no copy of these lists.
final permissionMatrixProvider =
    FutureProvider.autoDispose<Map<String, Set<String>>>((ref) async {
      final res = await Supabase.instance.client.rpc('get_permission_matrix');
      return parsePermissionMatrixResponse(res);
    }, retry: (_, _) => null);

Map<String, Set<String>> parsePermissionMatrixResponse(Object? response) {
  const operation = 'get_permission_matrix';
  final map = parseAdminRpcObject(response, operation: operation);
  return {
    for (final field in ['all', 'defaults', 'owner_only'])
      field: parseAdminRpcStringList(
        map[field],
        operation: operation,
        field: field,
      ).toSet(),
  };
}

Set<String> parseViewerEffectivePermissionsResponse(Object? response) {
  const operation = 'get_admin_permissions';
  final map = parseAdminRpcObject(response, operation: operation);
  if (map['authorized'] != true) {
    throw const FormatException(
      'get_admin_permissions did not authorize this read.',
    );
  }
  return parseAdminRpcStringList(
    map['effective'],
    operation: operation,
    field: 'effective',
  ).toSet();
}

/// The effective set of the admin reading this page (get_admin_permissions,
/// 651). Separate from the matrix because the matrix is about the vocabulary
/// and this is about one person: the page has to be able to say what the
/// reader actually holds, not only what a default would give him.
final viewerEffectivePermissionsProvider =
    FutureProvider.autoDispose<Set<String>>((ref) async {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return <String>{};
      final res = await client.rpc(
        'get_admin_permissions',
        params: {'p_admin_id': uid},
      );
      return parseViewerEffectivePermissionsResponse(res);
    }, retry: (_, _) => null);

/// Read-only table: every permission, whether the owner holds it, whether it is
/// a default for the reader's own level, whether the reader holds it right now,
/// and who may hand it out. Pure display; the server enforces everything.
///
/// The default column used to be headed "Admin (default)", which read as "every
/// admin has this". Since 875 the default set follows the admin's level - a
/// village admin defaults to ORDER_VIEW alone - so the column now says whose
/// default it is, and the reader's own holdings are a column of their own
/// instead of being inferred from the default.
class AdminRoleMatrixPage extends ConsumerWidget {
  const AdminRoleMatrixPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final async = ref.watch(permissionMatrixProvider);
    final held = ref.watch(viewerEffectivePermissionsProvider);
    final size = MediaQuery.sizeOf(context);
    final padding = size.width < 600 ? 16.0 : 32.0;
    // Below a phone's width, or at a large text scale, a four-column table has
    // no room left for words: at 320dp and 2x text the narrow columns broke
    // "Permission" and "Who can grant it" into one and two letters per line and
    // every row grew to ten lines. The same facts stacked read fine there, so
    // the table is for wide screens and the stack is for this one.
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final stacked = size.width < 360 || textScale > 1.3;

    Widget cell(String text, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Text(
        text,
        style: strong
            ? theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)
            : theme.textTheme.bodyMedium,
      ),
    );

    return Padding(
      padding: EdgeInsets.all(padding),
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.rolesMatrixLoadFailed),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => ref.invalidate(permissionMatrixProvider),
                child: Text(l10n.retry),
              ),
            ],
          ),
        ),
        data: (m) {
          // A failed lookup of the reader's own set is not the answer "holds
          // nothing": the column is left out rather than filled with dashes
          // that would read as "you hold none of this".
          final heldSet = held.asData?.value;
          final rows = buildPermissionMatrixRows(
            all: m['all']!,
            defaults: m['defaults']!,
            ownerOnly: m['owner_only']!,
            held: heldSet ?? const <String>{},
          );
          return ListView(
            children: [
              Text(l10n.rolesMatrixTitle, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              // At the stacked size the explanation is a screenful of text that
              // pushes the permissions off the first screen, so it goes after
              // them: whoever opened this page came for the list.
              if (!stacked) Text(l10n.rolesMatrixIntro),
              // The viewer lookup can fail on its own; the table is still worth
              // showing, but the hidden column needs a way back that does not
              // mean closing the page.
              if (held.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.rolesMatrixYouHoldFailed,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            ref.invalidate(viewerEffectivePermissionsProvider),
                        child: Text(l10n.retry),
                      ),
                    ],
                  ),
                ),
              for (final entry in kAdminPermissionGroups.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                  child: Text(
                    adminPermissionGroupLabel(l10n, entry.key),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (stacked)
                  Column(
                    children: [
                      for (final row in rows)
                        if (entry.value.contains(row.permission))
                          _StackedPermission(
                            row: row,
                            heldSet: heldSet,
                            l10n: l10n,
                            theme: theme,
                          ),
                    ],
                  )
                else
                  Table(
                    // The owner holds every code, so an Owner column was a
                    // column of "yes" that cost a fifth of the width the other
                    // columns need; the intro sentence still says it.
                    columnWidths: heldSet == null
                        ? const {
                            0: FlexColumnWidth(3),
                            1: FlexColumnWidth(1.4),
                            2: FlexColumnWidth(1.8),
                          }
                        : const {
                            0: FlexColumnWidth(3),
                            1: FlexColumnWidth(1.4),
                            2: FlexColumnWidth(1),
                            3: FlexColumnWidth(1.8),
                          },
                    border: TableBorder.all(color: theme.dividerColor),
                    children: [
                      TableRow(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                        ),
                        children: [
                          cell(l10n.rolesMatrixColPermission, strong: true),
                          cell(l10n.rolesMatrixColAdmin, strong: true),
                          if (heldSet != null)
                            cell(l10n.rolesMatrixColYouHold, strong: true),
                          cell(l10n.rolesMatrixColGrant, strong: true),
                        ],
                      ),
                      for (final row in rows)
                        if (entry.value.contains(row.permission))
                          TableRow(
                            children: [
                              cell(adminPermissionLabel(l10n, row.permission)),
                              cell(
                                row.defaultForViewerLevel
                                    ? l10n.rolesMatrixYes
                                    : l10n.rolesMatrixIfGranted,
                              ),
                              if (heldSet != null)
                                cell(
                                  row.heldByViewer
                                      ? l10n.rolesMatrixYouHoldYes
                                      : l10n.rolesMatrixYouHoldNo,
                                ),
                              cell(
                                row.ownerOnly
                                    ? l10n.rolesMatrixOwnerOnly
                                    : l10n.rolesMatrixOwnerOrSupervisor,
                              ),
                            ],
                          ),
                    ],
                  ),
              ],
              if (stacked) ...[
                const SizedBox(height: 24),
                Text(l10n.rolesMatrixIntro),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// One permission as a block: the name, then each fact with the table's own
/// column heading as its label. Used where a four-column table has no room for
/// words, which is a narrow phone or a large text scale.
class _StackedPermission extends StatelessWidget {
  const _StackedPermission({
    required this.row,
    required this.heldSet,
    required this.l10n,
    required this.theme,
  });

  final PermissionMatrixRow row;
  final Set<String>? heldSet;
  final AppLocalizations l10n;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    Widget fact(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.bodyMedium),
        ],
      ),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            adminPermissionLabel(l10n, row.permission),
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          fact(
            l10n.rolesMatrixColAdmin,
            row.defaultForViewerLevel
                ? l10n.rolesMatrixYes
                : l10n.rolesMatrixIfGranted,
          ),
          if (heldSet != null)
            fact(
              l10n.rolesMatrixColYouHold,
              row.heldByViewer
                  ? l10n.rolesMatrixYouHoldYes
                  : l10n.rolesMatrixYouHoldNo,
            ),
          fact(
            l10n.rolesMatrixColGrant,
            row.ownerOnly
                ? l10n.rolesMatrixOwnerOnly
                : l10n.rolesMatrixOwnerOrSupervisor,
          ),
        ],
      ),
    );
  }
}
