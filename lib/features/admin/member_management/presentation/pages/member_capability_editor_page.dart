import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/member_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/admin_permission_picker.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/extra_roles_section.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';

/// One pending change: [code] should end up explicitly granted ([grant]) or
/// not ([!grant]).
class CapabilityChange {
  const CapabilityChange(this.code, this.grant);
  final String code;
  final bool grant;
}

/// Pending edits as `code -> wanted`, reduced to the calls that actually
/// change something: a wanted value equal to the explicit grant is no change.
/// Revokes come first so a delegate never holds more than the target allows
/// mid-save.
List<CapabilityChange> pendingCapabilityChanges({
  required Set<String> explicit,
  required Map<String, bool> wanted,
}) {
  final out = <CapabilityChange>[
    for (final e in wanted.entries)
      if (explicit.contains(e.key) != e.value) CapabilityChange(e.key, e.value),
  ];
  out.sort((a, b) {
    if (a.grant != b.grant) return a.grant ? 1 : -1;
    return a.code.compareTo(b.code);
  });
  return out;
}

/// What the picker shows as "on": explicit grants and defaults, with pending
/// edits applied on top.
Set<String> capabilityShownOn({
  required Set<String> effective,
  required Set<String> explicit,
  required Map<String, bool> wanted,
}) {
  final on = {...effective};
  for (final e in wanted.entries) {
    if (e.value) {
      on.add(e.key);
    } else if (explicit.contains(e.key)) {
      on.remove(e.key);
    }
  }
  return on;
}

/// Full-screen role and capability editor for one member. Edits are collected
/// locally and written together by Save through the existing
/// grant/revoke RPCs; the server stays the only enforcer.
class MemberCapabilityEditorPage extends ConsumerStatefulWidget {
  const MemberCapabilityEditorPage({
    super.key,
    required this.memberId,
    required this.memberName,
    required this.role,
    required this.isAdmin,
    this.regionId,
    this.regionLabel,
  });

  final String memberId;
  final String memberName;
  final String role;
  final bool isAdmin;
  final String? regionId;
  final String? regionLabel;

  @override
  ConsumerState<MemberCapabilityEditorPage> createState() =>
      _MemberCapabilityEditorPageState();
}

class _MemberCapabilityEditorPageState
    extends ConsumerState<MemberCapabilityEditorPage> {
  final Map<String, bool> _wanted = {};
  bool _saving = false;

  Set<String> _codes(Map<String, dynamic> data, String key) =>
      (data[key] as List? ?? const []).map((e) => e.toString()).toSet();

  void _toggle(String code, bool value, Set<String> explicit) {
    setState(() {
      if (explicit.contains(code) == value) {
        _wanted.remove(code);
      } else {
        _wanted[code] = value;
      }
    });
  }

  Future<void> _save(Set<String> explicit, bool isOwner) async {
    final l10n = AppLocalizations.of(context);
    final scope = isOwner ? null : widget.regionId;
    if (!isOwner && (scope == null || scope.isEmpty)) {
      context.showAppSnackBar(l10n.permNeedAreaFirst);
      return;
    }
    final changes = pendingCapabilityChanges(
      explicit: explicit,
      wanted: _wanted,
    );
    if (changes.isEmpty) return;
    setState(() => _saving = true);
    final client = ref.read(supabaseClientProvider);
    var failed = 0;
    Object? lastError;
    for (final c in changes) {
      try {
        await client.rpc(
          c.grant ? 'grant_admin_permission' : 'revoke_admin_permission',
          params: {
            'p_admin_id': widget.memberId,
            'p_permission': c.code,
            'p_region_id': ?scope,
          },
        );
        _wanted.remove(c.code);
      } catch (e) {
        failed++;
        lastError = e;
      }
    }
    ref.invalidate(adminPermissionsProvider(widget.memberId));
    ref.invalidate(memberOpsProfileProvider(widget.memberId));
    ref.invalidate(memberOpsProvider);
    ref.invalidate(adminsListProvider);
    if (!mounted) return;
    setState(() => _saving = false);
    if (failed == 0) {
      context.showAppSnackBar(l10n.capEditorSaved);
    } else {
      final why = lastError == null
          ? ''
          : '\n${adminActionErrorText(context, lastError)}';
      context.showAppSnackBar(
        '${l10n.capEditorPartial(failed, changes.length)}$why',
        isError: true,
      );
    }
  }

  Future<bool> _confirmLeave() async {
    if (_wanted.isEmpty) return true;
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.capEditorLeaveTitle),
        content: Text(l10n.capEditorLeaveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.adminMgmtCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.capEditorLeaveYes),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final permsAsync = ref.watch(adminPermissionsProvider(widget.memberId));

    return PopScope(
      canPop: _wanted.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _confirmLeave()) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.capEditorTitle)),
        body: permsAsync.when(
          loading: _loading,
          error: (_, _) => _error(l10n),
          data: (data) {
            if (data['authorized'] == false) {
              return AppEmptyState(
                icon: Icons.lock_outline_rounded,
                title: l10n.capEditorTitle,
                message: l10n.capEditorNoAccess,
              );
            }
            final explicit = _codes(data, 'grants');
            final effective = _codes(data, 'effective');
            final shownOn = capabilityShownOn(
              effective: effective,
              explicit: explicit,
              wanted: _wanted,
            );
            final changes = pendingCapabilityChanges(
              explicit: explicit,
              wanted: _wanted,
            );
            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: AppSpacing.d16,
                      vertical: AppSpacing.d16,
                    ),
                    children: [
                      _header(context, l10n),
                      const SizedBox(height: AppSpacing.d16),
                      ExtraRolesSection(
                        memberId: widget.memberId,
                        primaryRole: widget.role,
                      ),
                      const SizedBox(height: AppSpacing.d8),
                      Text(
                        l10n.capEditorCapsTitle,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: AppSpacing.d8),
                      if (!widget.isAdmin)
                        _note(
                          context,
                          Icons.info_outline_rounded,
                          l10n.capEditorNotAdmin,
                        )
                      else ...[
                        _note(
                          context,
                          Icons.info_outline_rounded,
                          l10n.capEditorDefaultNote,
                        ),
                        const SizedBox(height: AppSpacing.d8),
                        AdminPermissionPicker(
                          granted: shownOn,
                          isOwner: isOwner,
                          defaultOnly: {
                            for (final c in effective)
                              if (!explicit.contains(c) &&
                                  !_wanted.containsKey(c))
                                c,
                          },
                          canChange: (code, isOn) {
                            if (_saving) return false;
                            if (!explicit.contains(code) &&
                                effective.contains(code) &&
                                !_wanted.containsKey(code)) {
                              return false;
                            }
                            return true;
                          },
                          onChanged: (code, value) =>
                              _toggle(code, value, explicit),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.isAdmin)
                  _footer(context, l10n, cs, changes.length, () {
                    _save(explicit, isOwner);
                  }, isOwner),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final area = widget.regionLabel;
    return Container(
      padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: cs.primary.withValues(alpha: 0.12),
            child: Icon(Icons.person_rounded, color: cs.primaryForeground),
          ),
          const SizedBox(width: AppSpacing.d12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.memberName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: AppSpacing.d4),
                Text(
                  area == null || area.isEmpty
                      ? l10n.capEditorScopeAll
                      : l10n.capEditorScopeArea(area),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _note(BuildContext context, IconData icon, String text) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppSpacing.d12,
        vertical: AppSpacing.d8,
      ),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppSpacing.d16, color: cs.primaryForeground),
          const SizedBox(width: AppSpacing.d8),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  Widget _footer(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme cs,
    int count,
    VoidCallback onSave,
    bool isOwner,
  ) {
    return Material(
      color: cs.surface,
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: cs.outlineVariant)),
          ),
          child: Row(
            children: [
              if (count > 0)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: AppSpacing.d12,
                  ),
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => setState(_wanted.clear),
                    child: Text(l10n.capEditorDiscard),
                  ),
                ),
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: FilledButton(
                    onPressed: count == 0 || _saving ? null : onSave,
                    child: _saving
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            count == 0
                                ? l10n.capEditorSaveNone
                                : l10n.capEditorSave(count),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loading() {
    final cs = Theme.of(context).colorScheme;
    Widget bar(double h) => Container(
      height: h,
      margin: const EdgeInsetsDirectional.only(bottom: AppSpacing.d12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
    );
    return ShimmerLoading(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsetsDirectional.all(AppSpacing.d16),
        children: [bar(72), bar(40), for (var i = 0; i < 6; i++) bar(56)],
      ),
    );
  }

  Widget _error(AppLocalizations l10n) => AppEmptyState(
    icon: Icons.error_outline_rounded,
    title: l10n.capEditorLoadFailedTitle,
    message: l10n.capEditorLoadFailedBody,
    actionLabel: l10n.retry,
    onAction: () => ref.invalidate(adminPermissionsProvider(widget.memberId)),
  );
}
