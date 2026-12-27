import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/admin/member_management/domain/permission_reach.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/permission_denials_section.dart'
    show viewerIsOwnerProvider;
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Every grant row on one admin, with its region.
///
/// Read straight from `admin_permission_grants` rather than through
/// `get_admin_permissions`, because that RPC answers with codes only and the
/// region is the whole question here. The table is readable by admins under its
/// existing RLS policy, the same way the denials card reads its own table.
final memberPermissionReachesProvider = FutureProvider.autoDispose
    .family<List<PermissionReach>, String>((ref, memberId) async {
      final client = ref.watch(supabaseClientProvider);
      final rows = await client
          .from('admin_permission_grants')
          .select('permission, region_id')
          .eq('admin_id', memberId);
      return parseGrantRows(rows as List);
    });

/// Where each permission an admin holds applies: everywhere, or one region.
///
/// The grant screen has always written the reach without ever showing it - the
/// member's single assigned region for a delegate, no region at all for the
/// owner - so two very different grants looked the same and neither could be
/// taken back precisely. This card shows every grant with its reach and lets
/// the owner add one (all of Egypt, or a region picked by name) or remove one.
///
/// Owner-only, like the denials card: the write paths are owner-only for the
/// codes this card manages, and a delegate's own grants are already written
/// per-region by the picker above it. Showing a delegate a set of controls the
/// server refuses is worse than not showing them.
class PermissionReachSection extends ConsumerStatefulWidget {
  const PermissionReachSection({super.key, required this.memberId});

  final String memberId;

  @override
  ConsumerState<PermissionReachSection> createState() =>
      _PermissionReachSectionState();
}

class _PermissionReachSectionState
    extends ConsumerState<PermissionReachSection> {
  String? _busyPermission;

  /// Runs one write and refreshes what it changed.
  ///
  /// [memberId] is the member the owner was looking at when they started, not
  /// [widget.memberId] read at commit time: the drawer can be pointed at
  /// another member while a dialog is open, and a write must never land on the
  /// member the owner is now looking at instead of the one they chose.
  Future<void> _write(
    Future<void> Function() call, {
    required String permission,
    required String memberId,
  }) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busyPermission = permission);
    try {
      await call();
      if (!mounted) return;
      ref.invalidate(memberPermissionReachesProvider(memberId));
      ref.invalidate(adminPermissionsProvider(memberId));
      context.showAppSnackBar(l10n.roleUpdated);
    } catch (e) {
      if (!mounted) return;
      // Re-read on failure too: the server may have deleted a different set of
      // rows than this screen believes it asked for.
      ref.invalidate(memberPermissionReachesProvider(memberId));
      context.showAppSnackBar(adminActionErrorMessage(l10n, e), isError: true);
    } finally {
      if (mounted) setState(() => _busyPermission = null);
    }
  }

  Future<void> _addReach(String permission) async {
    // Captured before the first await. The picker can be open while the drawer
    // moves to another member, and this grant belongs to the member whose row
    // the owner pressed Add on.
    final memberId = widget.memberId;
    final picked = await _ReachPickerDialog.show(context);
    if (picked == null || !mounted) return;
    if (!_stillOn(memberId)) return;

    final l10n = AppLocalizations.of(context);
    final current = await _freshRowsFor(memberId, permission);
    if (current == null || !mounted) return;
    final holdsEverywhere = current.any((row) => row.isEverywhere);

    if (holdsEverywhere && picked.regionId != null) {
      // Adding a region to a code that applies everywhere is a replacement, and
      // the two halves cannot be one call: 610 L9 makes a revoke with no region
      // clear every row of the code, so granting first and revoking after would
      // delete the row just written. The owner is told what the act costs
      // before it runs, and the rows it was built from are checked again at
      // commit.
      final ok = await ConfirmDialog.show(
        context,
        title: l10n.adminRegionScopeTitle,
        message: l10n.permissionReachReplaceEverywhere,
        confirmLabel: l10n.confirm,
        isDestructive: true,
      );
      if (!ok || !mounted) return;
      if (!_stillOn(memberId)) return;
      final again = await _freshRowsFor(memberId, permission);
      if (again == null || !mounted) return;
      if (reachSetChanged(snapshot: current, fresh: again)) {
        ref.invalidate(memberPermissionReachesProvider(memberId));
        context.showAppSnackBar(l10n.permissionReachChanged, isError: true);
        return;
      }
      await _replaceEverywhereWithRegion(
        memberId,
        permission,
        picked.regionId!,
      );
      return;
    }

    await _write(
      () => ref
          .read(supabaseClientProvider)
          .rpc(
            'grant_admin_permission',
            params: {
              'p_admin_id': memberId,
              'p_permission': permission,
              'p_region_id': picked.regionId,
            },
          ),
      permission: permission,
      memberId: memberId,
    );
  }

  /// Replace an everywhere grant with one region, in the only order 610 L9
  /// allows, and put the everywhere grant back if the second half fails.
  ///
  /// The revoke has to go first: a revoke with no region deletes every row of
  /// the code, including a region row written a moment earlier. That leaves a
  /// window where the admin holds nothing, so a failed grant is compensated
  /// immediately and the owner is told which of the three outcomes happened
  /// rather than being left to find out.
  Future<void> _replaceEverywhereWithRegion(
    String memberId,
    String permission,
    String regionId,
  ) async {
    final l10n = AppLocalizations.of(context);
    final client = ref.read(supabaseClientProvider);
    setState(() => _busyPermission = permission);
    try {
      await client.rpc(
        'revoke_admin_permission',
        params: {
          'p_admin_id': memberId,
          'p_permission': permission,
          'p_region_id': null,
        },
      );
      try {
        await client.rpc(
          'grant_admin_permission',
          params: {
            'p_admin_id': memberId,
            'p_permission': permission,
            'p_region_id': regionId,
          },
        );
        if (!mounted) return;
        context.showAppSnackBar(l10n.roleUpdated);
      } catch (e) {
        try {
          await client.rpc(
            'grant_admin_permission',
            params: {
              'p_admin_id': memberId,
              'p_permission': permission,
              'p_region_id': null,
            },
          );
          if (mounted) {
            context.showAppSnackBar(
              l10n.permissionReachReplaceFailedRestored,
              isError: true,
            );
          }
        } catch (_) {
          if (mounted) {
            context.showAppSnackBar(
              l10n.permissionReachReplaceFailedLost,
              isError: true,
            );
          }
        }
      }
    } catch (e) {
      if (!mounted) return;
      context.showAppSnackBar(adminActionErrorMessage(l10n, e), isError: true);
    } finally {
      if (mounted) {
        setState(() => _busyPermission = null);
        ref.invalidate(memberPermissionReachesProvider(memberId));
        ref.invalidate(adminPermissionsProvider(memberId));
      }
    }
  }

  /// Add a reach for any permission, not only one that already has a grant.
  Future<void> _pickPermissionToGrant() async {
    final memberId = widget.memberId;
    final granted = {
      for (final row
          in ref
                  .read(memberPermissionReachesProvider(memberId))
                  .asData
                  ?.value ??
              const <PermissionReach>[])
        row.permission,
    };
    final permission = await _PermissionChooserDialog.show(
      context,
      granted: granted,
    );
    if (permission == null || !mounted) return;
    if (!_stillOn(memberId)) return;
    await _addReach(permission);
  }

  /// False when the drawer has moved to another member since [memberId] was
  /// captured. Nothing is written in that case: the owner chose an act on one
  /// member, and acting on whoever happens to be selected now is the one
  /// outcome this screen must never produce.
  bool _stillOn(String memberId) {
    if (widget.memberId == memberId) return true;
    if (!mounted) return false;
    context.showAppSnackBar(
      AppLocalizations.of(context).permissionReachMemberChanged,
      isError: true,
    );
    return false;
  }

  Future<void> _removeReach(
    PermissionReach target,
    List<PermissionReach> codeRows, {
    bool retried = false,
  }) async {
    // Same capture as _addReach: the confirmation below is built from this
    // member's rows and must not be committed against another one.
    final memberId = widget.memberId;
    final l10n = AppLocalizations.of(context);
    final removesMore = revokeRemovesMoreThanTarget(
      codeRows: codeRows,
      target: target,
    );
    final language = Localizations.localeOf(context).languageCode;
    // The confirm has to carry the scope of the act, not just "are you sure":
    // a revoke with no region clears every row of that code (610 L9). The rows
    // are named the way the chips name them, not by id.
    var message = l10n.areYouSure;
    if (removesMore) {
      final named = <String>[];
      for (final row in revokedBy(codeRows: codeRows, target: target)) {
        named.add('• ${await _reachName(row, l10n, language)}');
      }
      if (!mounted) return;
      message = [l10n.areYouSure, '', ...named].join('\n');
    }
    final ok = await ConfirmDialog.show(
      context,
      title: l10n.delete,
      message: message,
      confirmLabel: l10n.delete,
      isDestructive: true,
    );
    if (!ok || !mounted) return;
    if (!_stillOn(memberId)) return;
    // The confirmation is a snapshot of intent, not a lock. Re-read the rows the
    // server holds for this code and refuse if they moved while the dialog was
    // open: an all-Egypt revoke deletes every row of the code (610 L9), so
    // committing against a stale list would remove a grant the owner never saw
    // listed. A refusal re-opens the confirmation against what is actually
    // there, once, so the owner sees the new list before deciding.
    final fresh = await _freshRowsFor(memberId, target.permission);
    if (fresh == null || !mounted) return;
    if (reachSetChanged(
      snapshot: codeRows.where((r) => r.permission == target.permission),
      fresh: fresh,
    )) {
      ref.invalidate(memberPermissionReachesProvider(memberId));
      context.showAppSnackBar(l10n.permissionReachChanged, isError: true);
      if (!retried && fresh.isNotEmpty) {
        await _removeReach(target, fresh, retried: true);
      }
      return;
    }
    await _write(
      () => ref
          .read(supabaseClientProvider)
          .rpc(
            'revoke_admin_permission',
            params: {
              'p_admin_id': memberId,
              'p_permission': target.permission,
              'p_region_id': target.regionId,
            },
          ),
      permission: target.permission,
      memberId: memberId,
    );
  }

  /// The grant rows the server holds right now for one code on one admin.
  /// Read from the table, not from the provider cache: the point is to find out
  /// whether the cached list the confirmation was built from is still true.
  /// Returns null when the read itself fails, which refuses the write rather
  /// than proceeding blind.
  Future<List<PermissionReach>?> _freshRowsFor(
    String memberId,
    String permission,
  ) async {
    try {
      final rows = await ref
          .read(supabaseClientProvider)
          .from('admin_permission_grants')
          .select('permission, region_id')
          .eq('admin_id', memberId)
          .eq('permission', permission);
      return parseGrantRows(rows as List);
    } catch (e) {
      if (!mounted) return null;
      context.showAppSnackBar(
        adminActionErrorMessage(AppLocalizations.of(context), e),
        isError: true,
      );
      return null;
    }
  }

  /// The name the same screen already shows on the chip, so the confirmation
  /// names the region a person is about to lose rather than its UUID. The id
  /// stays as the fallback for the one case where the name cannot be read.
  Future<String> _reachName(
    PermissionReach reach,
    AppLocalizations l10n,
    String language,
  ) async {
    final regionId = reach.regionId;
    if (regionId == null) return l10n.allEgypt;
    try {
      final region = await ref.read(regionByIdProvider(regionId).future);
      final name = region?.displayName(language);
      if (name != null && name.trim().isNotEmpty) return name;
    } catch (_) {
      // Fall through to the id: a wrong name would be worse than a raw one.
    }
    return regionId;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final owner = ref.watch(viewerIsOwnerProvider);
    if ((owner.asData?.value ?? false) != true) return const SizedBox.shrink();

    final reaches = ref.watch(memberPermissionReachesProvider(widget.memberId));
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.my_location_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.adminRegionScopeTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                // The card used to list only the codes that already had a grant
                // row, so a permission the admin did not hold at all had no row
                // and no way to add one: the owner could not give a delegate a
                // regional grant for something he had never been given.
                TextButton.icon(
                  onPressed: _pickPermissionToGrant,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(l10n.add),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              l10n.adminRegionScopeSubtitle,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            reaches.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(),
              ),
              error: (e, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(adminActionErrorMessage(l10n, e)),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () => ref.invalidate(
                        memberPermissionReachesProvider(widget.memberId),
                      ),
                      child: Text(l10n.retry),
                    ),
                  ),
                ],
              ),
              data: (rows) {
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(l10n.noData),
                  );
                }
                final grouped = reachesByPermission(rows);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final entry in grouped.entries)
                      _ReachRow(
                        permission: entry.key,
                        rows: entry.value,
                        busy: _busyPermission == entry.key,
                        onAdd: () => _addReach(entry.key),
                        onRemove: (reach) => _removeReach(reach, entry.value),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ReachRow extends StatelessWidget {
  const _ReachRow({
    required this.permission,
    required this.rows,
    required this.busy,
    required this.onAdd,
    required this.onRemove,
  });

  final String permission;
  final List<PermissionReach> rows;
  final bool busy;
  final VoidCallback onAdd;
  final void Function(PermissionReach reach) onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  adminPermissionLabel(l10n, permission),
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton.icon(
                onPressed: busy ? null : onAdd,
                icon: const Icon(Icons.add, size: 18),
                label: Text(l10n.add),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final reach in rows)
                InputChip(
                  label: _ReachLabel(reach: reach),
                  onDeleted: busy ? null : () => onRemove(reach),
                  deleteIcon: const Icon(Icons.close, size: 16),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A reach as a person reads it: "All Egypt", or the region's own name.
class _ReachLabel extends ConsumerWidget {
  const _ReachLabel({required this.reach});

  final PermissionReach reach;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final regionId = reach.regionId;
    if (regionId == null) return Text(l10n.allEgypt);
    final region = ref.watch(regionByIdProvider(regionId));
    final language = Localizations.localeOf(context).languageCode;
    final name = region.asData?.value?.displayName(language);
    return Text(name ?? regionId);
  }
}

/// Pick the reach of a new grant: everywhere, or one region by name.
class _ReachPickerDialog extends ConsumerStatefulWidget {
  const _ReachPickerDialog();

  /// Returns the chosen reach, where a null `regionId` means everywhere.
  static Future<({String? regionId})?> show(BuildContext context) =>
      showDialog<({String? regionId})>(
        context: context,
        builder: (_) => const _ReachPickerDialog(),
      );

  @override
  ConsumerState<_ReachPickerDialog> createState() => _ReachPickerDialogState();
}

class _ReachPickerDialogState extends ConsumerState<_ReachPickerDialog> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final query = _query.trim();
    final matches = query.isEmpty
        ? null
        : ref.watch(regionSearchProvider(query));
    return AlertDialog(
      title: Text(l10n.adminRegionScopeTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.public_rounded),
              title: Text(l10n.allEgypt),
              onTap: () => Navigator.of(context).pop((regionId: null)),
            ),
            TextField(
              controller: _search,
              decoration: InputDecoration(
                isDense: true,
                hintText: l10n.selectRegion,
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: matches == null
                  ? const SizedBox.shrink()
                  : matches.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: LinearProgressIndicator(),
                      ),
                      error: (e, _) => Text(adminActionErrorMessage(l10n, e)),
                      data: (regions) => ListView(
                        shrinkWrap: true,
                        children: [
                          for (final region in regions)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                region.displayName(
                                  Localizations.localeOf(context).languageCode,
                                ),
                              ),
                              onTap: () =>
                                  Navigator.of(context)
                                      .pop((regionId: region.id)),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}

/// Pick a permission code to give a reach. Every code in the catalogue is
/// offered, including ones the admin already holds: adding a region to a code
/// that is currently everywhere is a normal thing to want, and the reach card
/// has no other way to do it.
class _PermissionChooserDialog extends StatelessWidget {
  const _PermissionChooserDialog({required this.granted});

  final Set<String> granted;

  static Future<String?> show(
    BuildContext context, {
    required Set<String> granted,
  }) => showDialog<String>(
    context: context,
    builder: (_) => _PermissionChooserDialog(granted: granted),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l10n.rolesMatrixColPermission),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final entry in kAdminPermissionGroups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
                child: Text(
                  adminPermissionGroupLabel(l10n, entry.key),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              // 1433: the same filter the picker applies. A code that gates
              // nothing is refused by grant_admin_permission now, so offering
              // it here would produce a refusal the admin cannot act on.
              for (final code in entry.value.where(
                (c) => !adminPermissionGatesNothing(c),
              ))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(adminPermissionLabel(l10n, code)),
                  trailing: granted.contains(code)
                      ? Icon(
                          Icons.check,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        )
                      : null,
                  onTap: () => Navigator.of(context).pop(code),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }
}
