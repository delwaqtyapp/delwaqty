import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/admin/member_management/domain/admin_write_payloads.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One denial row, as 876 keeps it: one row per (admin, permission), and the
/// row is replaced - with a new `denied_at` - when the same permission is
/// denied again.
class AdminPermissionDenial {
  const AdminPermissionDenial({
    required this.permission,
    required this.deniedAt,
    required this.deniedAtRaw,
    this.reason,
  });

  final String permission;
  final DateTime deniedAt;

  /// `denied_at` exactly as the server sent it. The lift is compared by
  /// equality, so this is what goes back; the parsed value above is for
  /// display only.
  final String deniedAtRaw;
  final String? reason;

  static AdminPermissionDenial fromMap(Map<String, dynamic> row) {
    final raw = row['denied_at'] as String;
    return AdminPermissionDenial(
      permission: row['permission'] as String,
      deniedAt: DateTime.parse(raw).toLocal(),
      deniedAtRaw: raw,
      reason: row['reason'] as String?,
    );
  }
}

/// The denials on one admin. 876's select policy lets the owner read every
/// row and an admin read the rows about himself, so the same query serves both
/// screens; this card only renders for the owner.
final adminDenialsProvider = FutureProvider.autoDispose
    .family<List<AdminPermissionDenial>, String>((ref, adminId) async {
      final client = ref.watch(supabaseClientProvider);
      final rows = await client
          .from('admin_permission_denials')
          .select('permission, reason, denied_at')
          .eq('admin_id', adminId)
          .order('denied_at', ascending: false);
      return [
        for (final row in rows as List)
          AdminPermissionDenial.fromMap(row as Map<String, dynamic>),
      ];
    });

/// True only for the owner account. Both write paths below are owner-only in
/// the database (876 raises 'forbidden: owner only'), so the card stays hidden
/// rather than offering a button that is certain to be refused.
final viewerIsOwnerProvider = FutureProvider.autoDispose<bool>((ref) async {
  final client = ref.watch(supabaseClientProvider);
  final uid = client.auth.currentUser?.id;
  if (uid == null) return false;
  // Deliberately not `isOwnerByRole`: that helper turns a failed query into
  // `false`, which is the same answer as "this is not the owner" and would be
  // cached as a confirmed result. A failure has to stay a failure so the card
  // can offer the lookup again; the card is still closed while it is unknown.
  final row = await client
      .from('users')
      .select('role')
      .eq('id', uid)
      .maybeSingle();
  return row != null && row['role'] == 'owner';
});

/// Deny one permission to one admin, and lift it again.
///
/// The reason is required here even though the RPC accepts NULL: a denial with
/// no reason is the one thing nobody can reconstruct six months later, and the
/// audit row is only as useful as the reason on it.
class PermissionDenialsSection extends ConsumerStatefulWidget {
  const PermissionDenialsSection({super.key, required this.memberId});

  final String memberId;

  @override
  ConsumerState<PermissionDenialsSection> createState() =>
      _PermissionDenialsSectionState();
}

class _PermissionDenialsSectionState
    extends ConsumerState<PermissionDenialsSection> {
  bool _busy = false;

  /// The codes worth denying: the vocabulary the server accepts, minus the
  /// owner-only ones, which no admin can hold in the first place.
  static final List<String> _deniable = [
    for (final code in kAdminPermissionCodes)
      if (!isOwnerOnlyPermission(code)) code,
  ];

  String _failure(AppLocalizations l10n, Object error) {
    final text = appErrorDetail(error);
    if (text.contains('DENIAL_REPLACED')) return l10n.denialReplaced;
    if (text.contains('DENIAL_NOT_IDENTIFIED')) {
      return l10n.denialNotIdentified;
    }
    if (text.contains('OWNER_CANNOT_BE_DENIED')) {
      return l10n.denialOwnerCannotBeDenied;
    }
    if (text.contains('INVALID_PERMISSION') ||
        text.contains('Unknown permission')) {
      return l10n.denialUnknownPermission;
    }
    return adminActionErrorMessage(l10n, error);
  }

  Future<void> _run(Future<void> Function() call, String success) async {
    final l10n = AppLocalizations.of(context);
    // The member this request belongs to, captured before anything awaits. The
    // drawer can be pointed at another member while the call is in flight, and
    // `widget.memberId` would then be the new one: the refresh would land on a
    // member whose row never changed and the member who did change would keep
    // showing a denial that is already lifted.
    final memberId = widget.memberId;
    setState(() => _busy = true);
    try {
      await call();
      // The drawer can also be disposed while the call is in flight, and
      // invalidating a provider through a disposed ref throws - which would skip
      // both refreshes and leave the editor showing the old set. Nothing to
      // refresh once the widget is gone, so leave before touching ref.
      if (!mounted) return;
      ref.invalidate(adminDenialsProvider(memberId));
      // A denial changes the effective set the capability editor reads. That
      // provider is not autoDispose, so leaving it alone keeps showing a
      // permission as held after it was denied, until something else reloads.
      ref.invalidate(adminPermissionsProvider(memberId));
      context.showAppSnackBar(success);
    } catch (e) {
      if (!mounted) return;
      final text = appErrorDetail(e);
      // A conflict means the row this screen is holding is not the row the
      // server has. Re-read it before offering the next decision, rather than
      // showing a stale row that the next attempt will fail on again.
      if (text.contains('DENIAL_REPLACED') ||
          text.contains('DENIAL_NOT_IDENTIFIED')) {
        ref.invalidate(adminDenialsProvider(memberId));
      }
      context.showAppSnackBar(_failure(l10n, e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deny() async {
    final l10n = AppLocalizations.of(context);
    final result = await _PermissionReasonDialog.show(
      context,
      title: l10n.denialDenyTitle,
      confirmLabel: l10n.denialDeny,
      codes: _deniable,
    );
    if (result == null || !mounted) return;
    await _run(
      () => ref
          .read(supabaseClientProvider)
          .rpc(
            'owner_deny_admin_permission',
            params: denyPermissionParams(
              adminId: widget.memberId,
              permission: result.code,
              reason: result.reason,
            ),
          ),
      l10n.denialDenied,
    );
  }

  Future<void> _lift(AdminPermissionDenial denial) async {
    final l10n = AppLocalizations.of(context);
    final ok = await ConfirmDialog.show(
      context,
      title: l10n.denialLiftTitle,
      message: l10n.denialLiftBody(denial.permission),
      confirmLabel: l10n.denialLift,
    );
    if (!ok || !mounted) return;
    final result = await _PermissionReasonDialog.show(
      context,
      title: l10n.denialLiftTitle,
      confirmLabel: l10n.denialLift,
      fixedCode: denial.permission,
    );
    if (result == null || !mounted) return;
    // The denial the owner was shown is named by its timestamp, so a denial
    // made after this screen rendered is not the one this request clears.
    await _run(
      () => ref
          .read(supabaseClientProvider)
          .rpc(
            'owner_lift_admin_permission_denial',
            params: liftDenialParams(
              adminId: widget.memberId,
              permission: denial.permission,
              reason: result.reason,
              deniedAtIso: denial.deniedAtRaw,
            ),
          ),
      l10n.denialLifted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final owner = ref.watch(viewerIsOwnerProvider);
    if (owner.hasError) {
      // A failed lookup is not the answer "not the owner". The card stays
      // closed either way, but this gives the owner a way back instead of
      // silently losing both cards until the drawer is reopened.
      //
      // The message takes the card's full width and the action sits on its own
      // line: this drawer renders at 320 dp and the app runs at text scale 2,
      // where a ListTile title is squeezed between the leading icon and the
      // trailing button until the sentence breaks one word per line.
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.ownerCheckFailed,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => ref.invalidate(viewerIsOwnerProvider),
                  child: Text(l10n.retry),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if ((owner.asData?.value ?? false) != true) return const SizedBox.shrink();
    final denials = ref.watch(adminDenialsProvider(widget.memberId));
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.block, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.denialCardTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : _deny,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(l10n.denialDeny),
                ),
              ],
            ),
            denials.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(),
              ),
              error: (e, _) => Text(adminActionErrorMessage(l10n, e)),
              data: (rows) {
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(l10n.denialCardEmpty),
                  );
                }
                return Column(
                  children: [
                    for (final d in rows)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(d.permission),
                        subtitle: Text(
                          [
                            MaterialLocalizations.of(context)
                                .formatMediumDate(d.deniedAt),
                            if ((d.reason ?? '').trim().isNotEmpty) d.reason!,
                          ].join(' · '),
                        ),
                        trailing: TextButton(
                          onPressed: _busy ? null : () => _lift(d),
                          child: Text(l10n.denialLift),
                        ),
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

/// One dialog for both directions: pick a code (unless the code is fixed) and
/// write the reason. Nothing is sent without a reason.
class _PermissionReasonDialog extends StatefulWidget {
  const _PermissionReasonDialog({
    required this.title,
    required this.confirmLabel,
    this.codes,
    this.fixedCode,
  });

  final String title;
  final String confirmLabel;
  final List<String>? codes;
  final String? fixedCode;

  static Future<({String code, String reason})?> show(
    BuildContext context, {
    required String title,
    required String confirmLabel,
    List<String>? codes,
    String? fixedCode,
  }) => showDialog<({String code, String reason})>(
    context: context,
    builder: (_) => _PermissionReasonDialog(
      title: title,
      confirmLabel: confirmLabel,
      codes: codes,
      fixedCode: fixedCode,
    ),
  );

  @override
  State<_PermissionReasonDialog> createState() =>
      _PermissionReasonDialogState();
}

class _PermissionReasonDialogState extends State<_PermissionReasonDialog> {
  final _reason = TextEditingController();
  String? _code;

  @override
  void initState() {
    super.initState();
    _code = widget.fixedCode ?? widget.codes?.first;
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final reason = _reason.text.trim();
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.fixedCode == null)
            DropdownButtonFormField<String>(
              initialValue: _code,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.denialPermissionLabel,
              ),
              items: [
                for (final code in widget.codes ?? const <String>[])
                  DropdownMenuItem(value: code, child: Text(code)),
              ],
              onChanged: (v) => setState(() => _code = v),
            )
          else
            Text(
              widget.fixedCode!,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            autofocus: widget.fixedCode != null,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: l10n.denialReasonLabel,
              helperText: l10n.denialReasonHelper,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _code == null || reason.isEmpty
              ? null
              : () => Navigator.of(context).pop((code: _code!, reason: reason)),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
