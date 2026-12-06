import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/admin/member_management/domain/admin_write_payloads.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/permission_denials_section.dart'
    show viewerIsOwnerProvider;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The appointment rights this admin holds. 744's policy lets the owner read
/// every row and an admin read his own, so the same query serves both; the
/// card itself only renders for the owner.
final adminAppointmentRightsProvider = FutureProvider.autoDispose
    .family<List<AdminAppointmentRight>, String>((ref, adminId) async {
      final client = ref.watch(supabaseClientProvider);
      final rows = await client
          .from('admin_appointment_grants')
          .select('permission, region_id, granted_at')
          .eq('admin_id', adminId)
          .order('granted_at', ascending: false);
      final rights = [
        for (final row in rows as List)
          AdminAppointmentRight.fromMap(row as Map<String, dynamic>),
      ];
      final ids = {
        for (final right in rights)
          if (right.regionId != null) right.regionId!,
      };
      if (ids.isEmpty) return rights;
      // A right scoped to a region is only meaningful with the region's name
      // next to it; an id would make the owner guess which one he granted.
      final regions = await client
          .from('regions')
          .select('id, name_ar, name_en')
          .inFilter('id', ids.toList());
      // Both names are kept: which one is shown depends on the language the
      // card is rendered in, and that can change after the fetch.
      final names = <String, Map<String, dynamic>>{
        for (final row in regions as List)
          (row as Map<String, dynamic>)['id'] as String: row,
      };
      return [
        for (final right in rights)
          right.withRegionNames(
            nameAr: names[right.regionId]?['name_ar'] as String?,
            nameEn: names[right.regionId]?['name_en'] as String?,
          ),
      ];
    });

/// Whether this server build can take an appointment right back.
///
/// 917 drops the 3-argument `revoke_appointment_right` and replaces it with one
/// that also names the grant the confirmation was shown for. A deployment
/// carrying 744 but not 917 can still grant, and nothing can undo that grant:
/// the drawer would hand out a right the owner cannot revoke, which is worse
/// than not offering the button.
///
/// The probe calls the 4-argument signature with a permission that names no
/// row, so it deletes nothing and changes no grant. On 917 the server refuses it
/// by name; on a 744-only build PostgREST answers that no such function exists,
/// and that is the only answer that hides the grant.
final appointmentRevokePathProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  final client = ref.watch(supabaseClientProvider);
  final uid = client.auth.currentUser?.id;
  if (uid == null) return false;
  try {
    await client.rpc(
      'revoke_appointment_right',
      params: <String, dynamic>{
        'p_admin_id': uid,
        'p_permission': _probePermission,
        'p_region_id': null,
        'p_expected_granted_at': '1970-01-01T00:00:00Z',
      },
    );
    return true;
  } catch (e) {
    return !appointmentRevokePathMissing(e);
  }
});

/// A permission name no row can hold, so the probe cannot remove a grant.
const _probePermission = 'PROBE_APPOINTMENT_REVOKE_PATH';

/// Grant or revoke the right to appoint, for one admin.
///
/// 744 is explicit that only the owner writes this table, so appointment
/// rights never transfer: a delegate cannot hand on the power to appoint.
class AppointmentRightsSection extends ConsumerStatefulWidget {
  const AppointmentRightsSection({super.key, required this.memberId});

  final String memberId;

  @override
  ConsumerState<AppointmentRightsSection> createState() =>
      _AppointmentRightsSectionState();
}

class _AppointmentRightsSectionState
    extends ConsumerState<AppointmentRightsSection> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() call, String success) async {
    final l10n = AppLocalizations.of(context);
    // Captured before the await: the drawer can be pointed at another member
    // while the call is in flight, and the refresh belongs to the member this
    // request was about, not to whichever one is on screen when it returns.
    final memberId = widget.memberId;
    setState(() => _busy = true);
    try {
      await call();
      // A disposed drawer has nothing to refresh, and invalidating through a
      // disposed ref throws instead of refreshing.
      if (!mounted) return;
      ref.invalidate(adminAppointmentRightsProvider(memberId));
      context.showAppSnackBar(success);
    } catch (e) {
      if (!mounted) return;
      final text = appErrorDetail(e);
      // Both answers mean the screen's row is not the server's row: the grant
      // was replaced, or it is already gone. Re-read before the owner can act
      // on it again, and say which happened - a silent no-op would leave him
      // believing a right was removed when the one he confirmed was not there.
      if (text.contains('APPOINTMENT_GRANT_CHANGED') ||
          text.contains('No such appointment right')) {
        ref.invalidate(adminAppointmentRightsProvider(memberId));
      }
      final message = text.contains('APPOINTMENT_GRANT_CHANGED')
          ? l10n.appointmentGrantChanged
          : text.contains('No such appointment right')
          ? l10n.appointmentNoSuchRight
          : adminActionErrorMessage(l10n, e);
      context.showAppSnackBar(message, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _grant() async {
    final l10n = AppLocalizations.of(context);
    // The button is already disabled without this, but a grant that cannot be
    // revoked must not be reachable through any path: a right handed out on a
    // build with no revoke is a right the owner cannot take back.
    if (ref.read(appointmentRevokePathProvider).asData?.value != true) {
      context.showAppSnackBar(l10n.appointmentRevokePathMissing, isError: true);
      return;
    }
    final memberId = widget.memberId;
    final result = await _GrantAppointmentRightDialog.show(context);
    if (result == null || !mounted) return;
    await _run(
      () => ref
          .read(supabaseClientProvider)
          .rpc(
            'grant_appointment_right',
            params: grantAppointmentRightParams(
              adminId: memberId,
              permission: result.code,
              regionId: result.regionId,
            ),
          ),
      l10n.appointmentGranted,
    );
  }

  Future<void> _revoke(AdminAppointmentRight right) async {
    final l10n = AppLocalizations.of(context);
    // The confirmation names the region for the same reason the row does: an
    // unscoped right and the one scoped to Cairo are different rows, and the
    // owner is about to remove one of them.
    final region = right.label(
      Localizations.localeOf(context).languageCode,
      allRegions: l10n.appointmentAllRegions,
      unknownRegion: l10n.appointmentUnknownRegion,
    );
    final ok = await ConfirmDialog.show(
      context,
      title: l10n.appointmentRevokeTitle,
      message: l10n.appointmentRevokeBody(right.permission, region),
      confirmLabel: l10n.appointmentRevoke,
      isDestructive: true,
    );
    if (!ok || !mounted) return;
    // The region is part of the identity of the row: revoking the unscoped
    // right and revoking the one scoped to Cairo are different decisions.
    await _run(
      () => ref
          .read(supabaseClientProvider)
          .rpc(
            'revoke_appointment_right',
            params: revokeAppointmentRightParams(
              adminId: widget.memberId,
              right: right,
            ),
          ),
      l10n.appointmentRevoked,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final owner = ref.watch(viewerIsOwnerProvider);
    if ((owner.asData?.value ?? false) != true) return const SizedBox.shrink();
    final rights = ref.watch(adminAppointmentRightsProvider(widget.memberId));
    // Fail closed: unknown (still probing, or the probe itself failed) is not a
    // yes. Only a server that answered the versioned revoke gets the button.
    final canGrant =
        ref.watch(appointmentRevokePathProvider).asData?.value == true;
    final language = Localizations.localeOf(context).languageCode;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.how_to_reg, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.appointmentCardTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  onPressed: (_busy || !canGrant) ? null : _grant,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(l10n.appointmentGrant),
                ),
              ],
            ),
            if (!canGrant)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  l10n.appointmentRevokePathMissing,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            rights.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(),
              ),
              error: (e, _) => Text(adminActionErrorMessage(l10n, e)),
              data: (rows) {
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(l10n.appointmentCardEmpty),
                  );
                }
                return Column(
                  children: [
                    for (final r in rows)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(r.permission),
                        subtitle: Text(
                          [
                            r.label(
                              language,
                              allRegions: l10n.appointmentAllRegions,
                              unknownRegion: l10n.appointmentUnknownRegion,
                            ),
                            MaterialLocalizations.of(context)
                                .formatMediumDate(r.grantedAt),
                          ].join(' · '),
                        ),
                        trailing: TextButton(
                          onPressed: _busy ? null : () => _revoke(r),
                          child: Text(l10n.appointmentRevoke),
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

/// Pick the right and where it reaches. An empty region is a real choice - the
/// right applies everywhere - so it is offered as a switch, not as a cancel.
class _GrantAppointmentRightDialog extends StatefulWidget {
  const _GrantAppointmentRightDialog();

  static Future<({String code, String? regionId})?> show(
    BuildContext context,
  ) => showDialog<({String code, String? regionId})>(
    context: context,
    builder: (_) => const _GrantAppointmentRightDialog(),
  );

  @override
  State<_GrantAppointmentRightDialog> createState() =>
      _GrantAppointmentRightDialogState();
}

class _GrantAppointmentRightDialogState
    extends State<_GrantAppointmentRightDialog> {
  /// The rights 744 exists for: appointing admins and assigning their roles.
  /// The server accepts any valid code, but these are the ones the ladder
  /// reads, so they are the ones offered here.
  static const List<String> _codes = [
    'ADMIN_CREATE',
    'ADMIN_ROLE_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN',
  ];

  String? _code;
  bool _allRegions = true;
  Region? _region;

  @override
  void initState() {
    super.initState();
    _code = _codes.first;
  }

  Future<void> _pickRegion() async {
    final region = await RegionPickerSheet.show(context);
    if (region == null || !mounted) return;
    setState(() {
      _region = region;
      _allRegions = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    return AlertDialog(
      title: Text(l10n.appointmentGrantTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _code,
            isExpanded: true,
            decoration: InputDecoration(labelText: l10n.appointmentRightLabel),
            items: [
              for (final code in _codes)
                DropdownMenuItem(value: code, child: Text(code)),
            ],
            onChanged: (v) => setState(() => _code = v),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _allRegions,
            title: Text(l10n.appointmentAllRegions),
            onChanged: (v) => setState(() {
              _allRegions = v;
              if (v) _region = null;
            }),
          ),
          if (!_allRegions)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _pickRegion,
                icon: const Icon(Icons.place_outlined, size: 18),
                label: Text(
                  _region?.displayName(language) ??
                      l10n.appointmentChooseRegion,
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _code == null || (!_allRegions && _region == null)
              ? null
              : () =>
                    Navigator.of(context)
                        .pop((code: _code!, regionId: _region?.id)),
          child: Text(l10n.appointmentGrant),
        ),
      ],
    );
  }
}
