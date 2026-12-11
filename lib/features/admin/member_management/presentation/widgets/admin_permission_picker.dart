import 'package:flutter/material.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Groups where turning a permission ON asks "are you sure?" first and where
/// "select all" never applies: money and admin management.
const Set<AdminPermissionGroup> kConfirmPermissionGroups = {
  AdminPermissionGroup.finance,
  AdminPermissionGroup.admins,
};

/// The server's permission vocabulary: one permission per row with a switch,
/// in collapsible groups, with search.
///
/// * State is written out ("On" / "Off" / "Owner only"), never colour alone.
/// * Owner-only codes are locked for anyone but the owner (a client copy of
///   the server rule, for display only; the server decides). A locked row
///   explains itself when tapped and is not counted in "granted x of y".
/// * Groups holding a grant start open; searching opens every group with a
///   match and shows an empty state when nothing matches.
/// * Turning a permission on in the money or admin groups asks first.
/// * Group headers announce expanded/collapsed to screen readers.
///
/// [onChanged] performs the change (the drawer calls the server at once; the
/// promote sheet edits its selection). [busyCode] shows a spinner on a row.
class AdminPermissionPicker extends StatefulWidget {
  const AdminPermissionPicker({
    super.key,
    required this.granted,
    required this.isOwner,
    required this.onChanged,
    this.busyCode,
    this.canChange,
    this.defaultOnly = const {},
  });

  final Set<String> granted;
  final bool isOwner;
  final void Function(String code, bool value) onChanged;
  final String? busyCode;

  /// Extra rule from the caller (not an admin yet, a change in flight, ...).
  final bool Function(String code, bool isGranted)? canChange;

  /// Codes that are on only because the admin role gives them by default.
  /// They read "On by default" and are not counted as explicit grants.
  final Set<String> defaultOnly;

  @override
  State<AdminPermissionPicker> createState() => _AdminPermissionPickerState();
}

class _AdminPermissionPickerState extends State<AdminPermissionPicker> {
  final TextEditingController _search = TextEditingController();
  final Set<AdminPermissionGroup> _toggled = {};
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _locked(String code) => !widget.isOwner && isOwnerOnlyPermission(code);

  bool _isOpen(AdminPermissionGroup g, List<String> codes) {
    if (_query.isNotEmpty) return true;
    final byDefault = codes.any(widget.granted.contains);
    return byDefault != _toggled.contains(g);
  }

  Future<void> _change(
    AdminPermissionGroup group,
    String code,
    bool value,
  ) async {
    final l10n = AppLocalizations.of(context);
    if (value && kConfirmPermissionGroups.contains(group)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.permConfirmTitle),
          content: Text(l10n.permConfirmBody(adminPermissionLabel(l10n, code))),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.adminMgmtCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.permConfirmYes),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    widget.onChanged(code, value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final shown = <AdminPermissionGroup, List<String>>{};
    for (final e in kAdminPermissionGroups.entries) {
      final groupName = adminPermissionGroupLabel(l10n, e.key).toLowerCase();
      // Codes that gate nothing on the server are never offered: the grant
      // would save and change nothing (kAdminPermissionGatesNothing).
      final codes = e.value
          .where((c) => !adminPermissionGatesNothing(c))
          .where(
            (c) =>
                q.isEmpty ||
                adminPermissionLabel(l10n, c).toLowerCase().contains(q) ||
                groupName.contains(q),
          )
          .toList();
      if (codes.isNotEmpty) shown[e.key] = codes;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.isOwner)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: cs.primaryForeground,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.permOwnerOnlyHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        TextField(
          controller: _search,
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            isDense: true,
            hintText: l10n.search,
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: l10n.clear,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                  ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 4),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                l10n.permSearchEmpty,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        for (final e in shown.entries) _buildGroup(context, e.key, e.value),
      ],
    );
  }

  Widget _buildGroup(
    BuildContext context,
    AdminPermissionGroup group,
    List<String> codes,
  ) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final all = kAdminPermissionGroups[group]!;
    final locked = all.where(_locked).toList();
    final choosable = all.where((c) => !_locked(c)).toList();
    final grantedCount = choosable.where(widget.granted.contains).length;
    final open = _isOpen(group, all);
    final name = adminPermissionGroupLabel(l10n, group);
    final count = locked.isEmpty
        ? l10n.permGroupCount(grantedCount, choosable.length)
        : choosable.isEmpty
        ? l10n.permGroupAllLocked(locked.length)
        : l10n.permGroupCountLocked(
            grantedCount,
            choosable.length,
            locked.length,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: open,
          label: '$name, $count',
          excludeSemantics: true,
          onTap: () => setState(() {
            if (!_toggled.add(group)) _toggled.remove(group);
          }),
          child: InkWell(
            onTap: _query.isNotEmpty
                ? null
                : () => setState(() {
                    if (!_toggled.add(group)) _toggled.remove(group);
                  }),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          count,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: grantedCount > 0
                                ? cs.primaryForeground
                                : cs.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open)
          for (final code in codes) _row(context, group, code),
        const Divider(height: 1),
      ],
    );
  }

  Widget _row(BuildContext context, AdminPermissionGroup group, String code) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isOn = widget.granted.contains(code);
    final locked = _locked(code);
    final callerOk = widget.canChange?.call(code, isOn) ?? true;
    final busy = widget.busyCode == code;
    final enabled = !locked && callerOk && widget.busyCode == null;
    final solidOn = isOn;
    final label = adminPermissionLabel(l10n, code);
    // A locked row the admin holds reads "On · owner only", so a delegate can
    // see what the admin has without being able to change it.
    final state = locked
        ? (isOn ? l10n.permStateOnOwnerOnly : l10n.permStateOwnerOnly)
        : (isOn
              ? (widget.defaultOnly.contains(code)
                    ? l10n.capEditorStateDefault
                    : l10n.permStateOn)
              : l10n.permStateOff);
    return MergeSemantics(
      child: Semantics(
        label: '$label, $state',
        child: InkWell(
          onTap: locked
              ? () => context.showAppSnackBar(l10n.permLockedReason)
              : enabled
              ? () => _change(group, code, !isOn)
              : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: theme.textTheme.bodyMedium),
                        Text(
                          state,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: solidOn ? FontWeight.w700 : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (locked)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: Icon(
                        Icons.lock_outline_rounded,
                        size: 18,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  if (busy)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    ExcludeSemantics(
                      child: Switch(
                        value: isOn,
                        onChanged: enabled
                            ? (v) => _change(group, code, v)
                            : null,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
