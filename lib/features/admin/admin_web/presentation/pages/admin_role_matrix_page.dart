import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// What the server says about permissions (get_permission_matrix, 651/766):
/// every valid code, the default set, the owner-only codes, and the codes a
/// delegate reaches only through an owner appointment right. The client keeps
/// no copy of these lists.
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
        'appointment_only': set('appointment_only'),
      };
    });

/// Read-only table: every permission, who holds it by default, and who may
/// hand it out. Pure display; the server enforces everything.
class AdminRoleMatrixPage extends ConsumerWidget {
  const AdminRoleMatrixPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final async = ref.watch(permissionMatrixProvider);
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
          final known = m['all']!;
          final defaults = m['defaults']!;
          final ownerOnly = m['owner_only']!;
          final appointmentOnly = m['appointment_only'] ?? const <String>{};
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
                  columnWidths: const {
                    0: FlexColumnWidth(3),
                    1: FlexColumnWidth(1),
                    2: FlexColumnWidth(1.4),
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
                        cell(l10n.rolesMatrixColOwner, strong: true),
                        cell(l10n.rolesMatrixColAdmin, strong: true),
                        cell(l10n.rolesMatrixColGrant, strong: true),
                      ],
                    ),
                    for (final code in entry.value)
                      if (known.contains(code))
                        TableRow(
                          children: [
                            cell(adminPermissionLabel(l10n, code)),
                            cell(l10n.rolesMatrixYes),
                            cell(
                              defaults.contains(code)
                                  ? l10n.rolesMatrixYes
                                  : l10n.rolesMatrixIfGranted,
                            ),
                            cell(
                              ownerOnly.contains(code)
                                  ? l10n.rolesMatrixOwnerOnly
                                  : appointmentOnly.contains(code)
                                  ? l10n.permAppointmentRight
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
