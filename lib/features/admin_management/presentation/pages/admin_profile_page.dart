import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart'
    show adminIsOwnerProvider, adminOwnerCheckFailedProvider;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/features/admin_management/domain/entities/admin_account.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/features/admin_management/presentation/widgets/admin_role_label.dart';

class AdminManagementProfilePage extends ConsumerStatefulWidget {
  const AdminManagementProfilePage({required this.adminId, super.key});

  final String adminId;

  @override
  ConsumerState<AdminManagementProfilePage> createState() =>
      _AdminProfilePageState();
}

class _AdminProfilePageState extends ConsumerState<AdminManagementProfilePage> {
  // L1: permission search state (grouped chips below filter live).
  final _permSearchCtrl = TextEditingController();
  String _permQuery = '';

  @override
  void dispose() {
    _permSearchCtrl.dispose();
    super.dispose();
  }

  bool get _isSelf {
    final me = Supabase.instance.client.auth.currentUser?.id;
    return me == widget.adminId;
  }

  Future<void> _runWithSnack(Future<void> Function() action, String ok) async {
    final loc = AppLocalizations.of(context);
    try {
      await action();
      if (mounted) {
        ref.invalidate(adminDetailProvider(widget.adminId));
        ref.invalidate(adminsListProvider);
        ScaffoldMessenger.of(context)
            .showTrackedSnackBar(SnackBar(content: Text(ok)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(
              isAdminOwnerOnlyError(e)
                  ? loc.adminOwnerOnly
                  : loc.adminMgmtFailed,
            ),
          ),
        );
      }
    }
  }

  Future<String?> _askReason(BuildContext context, AppLocalizations loc) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(loc.adminMgmtReason),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(hintText: loc.adminMgmtReasonHint),
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(loc.adminMgmtCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(loc.adminMgmtConfirm),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final detail = ref.watch(adminDetailProvider(widget.adminId));
    final perms = ref.watch(adminPermissionsProvider(widget.adminId));
    final audit = ref.watch(adminAuditProvider(widget.adminId));
    // L3: the owner check fails closed to false; the banner below tells
    // the viewer the check itself failed. Owner-only permissions are
    // not offered in the grant/revoke dialogs until the check succeeds;
    // the other buttons stay visible and the server decides on attempt.
    final viewerIsOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final ownerCheckFailed = ref.watch(adminOwnerCheckFailedProvider);
    // M3: a VERIFICATION_GRANT holder can only be moved by the owner.
    final holdsVerification = perms.maybeWhen(
      data: (p) => (p['effective'] as List? ?? const [])
          .map((e) => e.toString())
          .contains('VERIFICATION_GRANT'),
      orElse: () => false,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(loc.adminMgmtProfile),
        leading: IconButton(
          tooltip: loc.back,
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/admin/admins');
            }
          },
        ),
      ),
      body: widget.adminId.isEmpty
          ? Center(child: Text(loc.adminMgmtNotFound))
          : detail.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(loc.adminMgmtFailed)),
              data: (account) {
                if (account == null) {
                  return Center(child: Text(loc.adminMgmtNotFound));
                }
                final isOwner = account.role == 'owner';
                final canManage = !_isSelf && !isOwner;

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (ownerCheckFailed)
                      _warningBanner(
                        Icons.warning_amber,
                        loc.adminOwnerCheckFailed,
                      ),
                    if (holdsVerification && !viewerIsOwner)
                      _warningBanner(
                        Icons.lock,
                        loc.adminMgmtVerificationGrantOwnerOnly,
                      ),
                    _section(loc.adminMgmtIdentity, [
                      _row(
                        loc.adminMgmtFullName,
                        account.fullName ?? loc.adminMgmtUnknown,
                      ),
                      _row(loc.adminMgmtEmail, account.email),
                      _row(loc.adminMgmtId, account.id),
                      _row(
                        loc.adminMgmtCreatedAt,
                        account.createdAt?.toLocal().toString().split('.')[0] ??
                            loc.adminMgmtUnknown,
                      ),
                    ]),
                    _section(loc.adminMgmtAccountStatus, [
                      _row(
                        loc.adminMgmtStatus,
                        account.isActive
                            ? loc.adminMgmtStatusActive
                            : loc.adminMgmtStatusInactive,
                      ),
                      _row(loc.adminMgmtLastActivity, loc.adminMgmtNotTracked),
                    ]),
                    _section(loc.adminMgmtRole, [
                      _row(
                        loc.adminMgmtRoleLabel,
                        adminRoleLabel(loc, account.role),
                      ),
                      if (canManage)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            icon: const Icon(Icons.badge),
                            label: Text(loc.adminMgmtAssignRole),
                            onPressed: () => _assignRole(context, loc, account),
                          ),
                        ),
                    ]),
                    _section(loc.adminMgmtHierarchy, [
                      _row(
                        loc.adminMgmtSupervisor,
                        account.supervisorEmail ?? loc.adminMgmtNone,
                      ),
                      if (canManage)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            icon: const Icon(Icons.swap_horiz),
                            label: Text(loc.adminMgmtChangeSupervisor),
                            onPressed: () =>
                                _changeSupervisor(context, loc, account),
                          ),
                        ),
                    ]),
                    _section(loc.adminMgmtRegionScope, [
                      _row(
                        loc.adminMgmtRegion,
                        account.regionName ?? loc.adminMgmtNone,
                      ),
                      _row(
                        loc.adminMgmtScope,
                        account.scope == AdminScope.self
                            ? loc.adminMgmtScopeSelf
                            : account.scope == AdminScope.descendants
                            ? loc.adminMgmtScopeDescendants
                            : loc.adminMgmtUnknown,
                      ),
                      if (canManage)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            icon: const Icon(Icons.map),
                            label: Text(loc.adminMgmtAssignRegion),
                            onPressed: () =>
                                _assignRegion(context, loc, account),
                          ),
                        ),
                    ]),
                    _section(loc.adminMgmtPermissions, [
                      perms.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (e, _) => Text(loc.adminMgmtFailed),
                        data: (p) {
                          final effective =
                              (p['effective'] as List? ?? const [])
                                  .map((e) => e.toString())
                                  .toList();
                          final granted = (p['grants'] as List? ?? const [])
                              .map((e) => e.toString())
                              .toList();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // L1: grouped, labelled, searchable -- the
                              // old view was raw codes as bare chips.
                              _permissionGroups(loc, effective, granted),
                              if (canManage)
                                Row(
                                  children: [
                                    TextButton.icon(
                                      icon: const Icon(Icons.add),
                                      label: Text(loc.adminMgmtGrant),
                                      onPressed: () => _grantPermission(
                                        context,
                                        loc,
                                        account,
                                        granted,
                                      ),
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.remove),
                                      label: Text(loc.adminMgmtRevoke),
                                      onPressed: () => _revokePermission(
                                        context,
                                        loc,
                                        account,
                                        granted,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          );
                        },
                      ),
                    ]),
                    _section(loc.adminMgmtAudit, [
                      audit.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (e, _) => Text(loc.adminMgmtFailed),
                        data: (entries) {
                          if (entries.isEmpty) {
                            return Text(loc.adminMgmtNoAudit);
                          }
                          return Column(
                            children: entries
                                .map(
                                  // Stacked lines: action, resource and
                                  // timestamp each get the full width, so
                                  // nothing is squeezed beside a trailing.
                                  (e) => Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _auditActionLabel(loc, e.action),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                        Text(
                                          '${_auditResourceLabel(loc, e.resource)}${e.resourceId != null ? ' • ${e.resourceId}' : ''}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                        if (e.timestamp != null)
                                          Text(
                                            e.timestamp!
                                                .toLocal()
                                                .toString()
                                                .split('.')[0],
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                          );
                        },
                      ),
                    ]),
                    if (canManage)
                      _section(loc.adminMgmtActions, [
                        if (account.isActive)
                          FilledButton.icon(
                            icon: const Icon(Icons.block),
                            label: Text(loc.adminMgmtDeactivate),
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.red.shade700,
                            ),
                            onPressed: () => _deactivate(context, loc, account),
                          )
                        else
                          FilledButton.icon(
                            icon: const Icon(Icons.restart_alt),
                            label: Text(loc.adminMgmtReactivate),
                            onPressed: () => _reactivate(context, loc, account),
                          ),
                      ]),
                  ],
                );
              },
            ),
    );
  }

  Widget _warningBanner(IconData icon, String text) {
    // Dark-aware warning tint, same pattern as the _StatusBadge in the
    // commission top-ups page: the amber shades were light-only (a
    // near-white fill in dark mode). The text color is the darker
    // warningTextLight on light surfaces, which passes 4.5:1 on the tint.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = dark ? AppColors.warningDark : AppColors.warningTextLight;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        borderRadius: AppSpacing.borderRadiusMd,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  /// L1: effective permissions grouped by catalog group with plain
  /// labels, a lock on owner-only codes, per-group counts, and a live
  /// search. Explicitly granted codes keep the blue tint; the rest are
  /// inherited from the default matrix. Codes outside the catalog
  /// (future codes) are shown trailing under the Effective header.
  Widget _permissionGroups(
    AppLocalizations loc,
    List<String> effective,
    List<String> granted,
  ) {
    final grantedSet = granted.toSet();
    final (:grouped, :ungrouped) = groupEffectivePermissions(
      effective,
      _permQuery,
      labelOf: (c) => adminPermissionLabel(loc, c),
    );
    // Granted-chip tint: the old Colors.blue.shade50 was light-only.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final grantedTint = (dark ? AppColors.infoDark : AppColors.infoLight)
        .withValues(alpha: 0.14);
    final sections = <Widget>[
      TextField(
        controller: _permSearchCtrl,
        decoration: InputDecoration(
          hintText: loc.adminMgmtPermSearch,
          prefixIcon: const Icon(Icons.search),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onChanged: (v) => setState(() => _permQuery = v),
      ),
      // Legend: a blue chip means explicitly granted; the rest are
      // inherited from the default matrix.
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Chip(
          label: Text(loc.adminMgmtGranted),
          visualDensity: VisualDensity.compact,
          backgroundColor: grantedTint,
        ),
      ),
    ];
    for (final entry in grouped.entries) {
      sections.add(
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(
            '${adminPermissionGroupLabel(loc, entry.key)} (${entry.value.length})',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      );
      sections.add(
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: entry.value
              .map(
                (c) => _permissionChip(
                  loc,
                  c,
                  grantedSet.contains(c),
                  grantedTint,
                ),
              )
              .toList(),
        ),
      );
    }
    if (ungrouped.isNotEmpty) {
      sections.add(
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(
            '${loc.adminMgmtEffective} (${ungrouped.length})',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      );
      sections.add(
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: ungrouped
              .map(
                (c) => _permissionChip(
                  loc,
                  c,
                  grantedSet.contains(c),
                  grantedTint,
                ),
              )
              .toList(),
        ),
      );
    }
    if (grouped.isEmpty && ungrouped.isEmpty) {
      sections.add(
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(loc.noResults),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: sections,
    );
  }

  Widget _permissionChip(
    AppLocalizations loc,
    String code,
    bool granted,
    Color grantedTint,
  ) {
    final chip = Chip(
      label: Text(adminPermissionLabel(loc, code)),
      // A finance code is not delegable, but a delegate can hold it once the
      // owner has given them an appointment right (744 G4 + R1), so it reads
      // as "by owner appointment" rather than as a lock that says nobody but
      // the owner can ever have it.
      avatar: isAppointmentPermission(code)
          ? const Icon(Icons.verified_user_outlined, size: 14)
          : isOwnerOnlyPermission(code)
          ? const Icon(Icons.lock, size: 14)
          : null,
      visualDensity: VisualDensity.compact,
      backgroundColor: granted ? grantedTint : null,
    );
    return isAppointmentPermission(code)
        ? Tooltip(message: loc.permAppointmentRight, child: chip)
        : chip;
  }

  Widget _section(String title, List<Widget> children) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            // At large text scales a full-scale label wraps mid-word and
            // leaves an orphan letter ("البريد الإلكترون" / "ي"); grow the
            // label slower so words stay whole.
            textScaler: TextScaler.linear(
              MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5),
            ),
          ),
        ),
        // Emails wrap cleanly after the '@' instead of mid-word, and the
        // value grows slower at large text scales (like the label) so the
        // second segment does not break mid-word either.
        Expanded(
          flex: 3,
          child: Text(
            value.replaceAll('@', '@\u200B'),
            textScaler: TextScaler.linear(
              MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5),
            ),
          ),
        ),
      ],
    ),
  );

  Future<void> _deactivate(
    BuildContext context,
    AppLocalizations loc,
    AdminAccount account,
  ) async {
    final reason = await _askReason(context, loc);
    if (reason == null) return;
    await _runWithSnack(
      () => ref
          .read(adminActionProvider.notifier)
          .deactivate(id: account.id, adminId: account.id, reason: reason),
      loc.adminMgmtDeactivated,
    );
  }

  Future<void> _reactivate(
    BuildContext context,
    AppLocalizations loc,
    AdminAccount account,
  ) async {
    final reason = await _askReason(context, loc);
    if (reason == null) return;
    await _runWithSnack(
      () => ref
          .read(adminActionProvider.notifier)
          .reactivate(id: account.id, adminId: account.id, reason: reason),
      loc.adminMgmtReactivated,
    );
  }

  Future<void> _assignRole(
    BuildContext context,
    AppLocalizations loc,
    AdminAccount account,
  ) async {
    final reason = await _askReason(context, loc);
    if (reason == null) return;
    if (!context.mounted) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(loc.adminMgmtSelectRole),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(loc.adminMgmtRoleAdmin),
              onTap: () => Navigator.of(ctx).pop('admin'),
            ),
            ListTile(
              title: Text(loc.adminMgmtRoleOwner),
              onTap: () => Navigator.of(ctx).pop('owner'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(loc.adminMgmtCancel),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await _runWithSnack(
      () => ref
          .read(adminActionProvider.notifier)
          .assignRole(
            id: account.id,
            adminId: account.id,
            role: picked,
            reason: reason,
          ),
      loc.adminMgmtRoleUpdated,
    );
  }

  Future<void> _changeSupervisor(
    BuildContext context,
    AppLocalizations loc,
    AdminAccount account,
  ) async {
    final reason = await _askReason(context, loc);
    if (reason == null) return;
    final admins = await ref.read(adminsListProvider.future);
    // L4: deactivated admins are not offered -- the server refuses
    // them anyway (_admin_exec_supervisor checks the new supervisor
    // is active), so offering them only produces a failed save.
    final candidates = admins
        .where((a) => a.id != account.id && a.role != 'owner' && a.isActive)
        .toList();
    if (!context.mounted) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(loc.adminMgmtSelectSupervisor),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: candidates
                .map(
                  (a) => ListTile(
                    title: Text(a.fullName ?? a.email),
                    onTap: () => Navigator.of(ctx).pop(a.id),
                  ),
                )
                .toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(loc.adminMgmtCancel),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await _runWithSnack(
      () => ref
          .read(adminActionProvider.notifier)
          .changeSupervisor(
            id: account.id,
            adminId: account.id,
            newSupervisorId: picked,
            reason: reason,
          ),
      loc.adminMgmtSupervisorUpdated,
    );
  }

  Future<void> _assignRegion(
    BuildContext context,
    AppLocalizations loc,
    AdminAccount account,
  ) async {
    final reason = await _askReason(context, loc);
    if (reason == null) return;
    String? regionId;
    String? regionName;
    String scope = 'descendants';
    if (!context.mounted) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (c, setSt) => AlertDialog(
          title: Text(loc.adminMgmtSelectRegion),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RegionSelectorButton(
                label: loc.adminMgmtSelectRegion,
                selectedName: regionName,
                onTap: () async {
                  final selected = await RegionPickerSheet.show(
                    c,
                    selectedRegionId: regionId,
                  );
                  if (selected != null && c.mounted) {
                    final lang = Localizations.localeOf(c).languageCode;
                    setSt(() {
                      regionId = selected.id;
                      regionName = selected.displayName(lang);
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'descendants',
                    label: Text(loc.adminMgmtScopeDescendants),
                  ),
                  ButtonSegment(
                    value: 'self',
                    label: Text(loc.adminMgmtScopeSelf),
                  ),
                ],
                selected: {scope},
                onSelectionChanged: (v) => setSt(() => scope = v.first),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(loc.adminMgmtCancel),
            ),
            FilledButton(
              onPressed: regionId == null
                  ? null
                  : () => Navigator.of(ctx).pop(regionId),
              child: Text(loc.adminMgmtConfirm),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await _runWithSnack(
      () => ref
          .read(adminActionProvider.notifier)
          .assignRegion(
            id: account.id,
            adminId: account.id,
            regionId: picked,
            scope: scope,
          ),
      loc.adminMgmtRegionUpdated,
    );
  }

  /// A delegate's grant or revoke is per area (the admin's own); the owner's
  /// stays unscoped. Null for a delegate means the admin has no area yet.
  String? _delegateScope(bool isOwner, AdminAccount account) {
    if (isOwner) return null;
    final r = account.regionId;
    return (r == null || r.isEmpty) ? null : r;
  }

  Future<void> _grantPermission(
    BuildContext context,
    AppLocalizations loc,
    AdminAccount account,
    List<String> granted,
  ) async {
    final isOwner = ref.read(adminIsOwnerProvider).value ?? false;
    final scope = _delegateScope(isOwner, account);
    if (!isOwner && scope == null) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(loc.permNeedAreaFirst)));
      return;
    }
    // Real server vocabulary only; owner-only codes are not offered to a
    // delegate (the server refuses them anyway).
    final options = kAdminPermissionCodes
        .where(
          (p) => !granted.contains(p) && (isOwner || !isOwnerOnlyPermission(p)),
        )
        .toList();
    if (!mounted) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(loc.adminMgmtGrant),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: options
                .map(
                  (p) => ListTile(
                    title: Text(adminPermissionLabel(loc, p)),
                    onTap: () => Navigator.of(ctx).pop(p),
                  ),
                )
                .toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(loc.adminMgmtCancel),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await _runWithSnack(
      () => ref
          .read(adminActionProvider.notifier)
          .grantPermission(
            id: account.id,
            adminId: account.id,
            permission: picked,
            regionId: scope,
          ),
      loc.adminMgmtGrantedUpdated,
    );
  }

  Future<void> _revokePermission(
    BuildContext context,
    AppLocalizations loc,
    AdminAccount account,
    List<String> granted,
  ) async {
    final isOwnerNow = ref.read(adminIsOwnerProvider).value ?? false;
    // A delegate can only revoke what the server lets them: owner-only codes
    // are not offered (the server refuses them). Out-of-scope rows are
    // refused with a plain line.
    final revocable = revocablePermissions(granted, isOwner: isOwnerNow);
    if (revocable.isEmpty) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(loc.adminMgmtNoGrants)));
      return;
    }
    final isOwner = ref.read(adminIsOwnerProvider).value ?? false;
    final scope = _delegateScope(isOwner, account);
    if (!isOwner && scope == null) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(loc.permNeedAreaFirst)));
      return;
    }
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(loc.adminMgmtRevoke),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: revocable
                .map(
                  (p) => ListTile(
                    title: Text(adminPermissionLabel(loc, p)),
                    onTap: () => Navigator.of(ctx).pop(p),
                  ),
                )
                .toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(loc.adminMgmtCancel),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await _runWithSnack(
      () => ref
          .read(adminActionProvider.notifier)
          .revokePermission(
            id: account.id,
            adminId: account.id,
            permission: picked,
            regionId: scope,
          ),
      loc.adminMgmtGrantedUpdated,
    );
  }
}

String _auditActionLabel(AppLocalizations l10n, String action) {
  switch (action) {
    case 'role_updated':
      return l10n.roleUpdated;
    default:
      return action.replaceAll('_', ' ');
  }
}

String _auditResourceLabel(AppLocalizations l10n, String resource) {
  switch (resource) {
    case 'admin_management':
      return l10n.adminManagement;
    default:
      return resource.replaceAll('_', ' ');
  }
}
