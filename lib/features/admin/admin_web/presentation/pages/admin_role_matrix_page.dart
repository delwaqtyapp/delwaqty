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
      final map = Map<String, dynamic>.from(res as Map);
      Set<String> set(String k) =>
          (map[k] as List? ?? const []).map((e) => e.toString()).toSet();
      return {
        'all': set('all'),
        'defaults': set('defaults'),
        'owner_only': set('owner_only'),
      };
    });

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
      final map = res is Map ? Map<String, dynamic>.from(res) : const {};
      return ((map['effective'] as List?) ?? const [])
          .map((e) => e.toString())
          .toSet();
    });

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
    final padding = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 32.0;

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
              Text(l10n.rolesMatrixIntro),
              for (final entry in kAdminPermissionGroups.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                  child: Text(
                    adminPermissionGroupLabel(l10n, entry.key),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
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
            ],
          );
        },
      ),
    );
  }
}
