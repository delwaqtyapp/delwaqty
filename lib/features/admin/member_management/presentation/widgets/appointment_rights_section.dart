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
    setState(() => _busy = true);
    try {
      await call();
      ref.invalidate(adminAppointmentRightsProvider(widget.memberId));
      if (!mounted) return;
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
        ref.invalidate(adminAppointmentRightsProvider(widget.memberId));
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
    final result = await _GrantAppointmentRightDialog.show(context);
    if (result == null || !mounted) return;
    await _run(
      () => ref
          .read(supabaseClientProvider)
          .rpc(
            'grant_appointment_right',
            params: grantAppointmentRightParams(
              adminId: widget.memberId,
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
                  onPressed: _busy ? null : _grant,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(l10n.appointmentGrant),
                ),
              ],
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
