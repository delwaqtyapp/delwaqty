import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_browser.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart'
    show adminIsOwnerProvider;
import 'package:delwaqty/l10n/app_localizations.dart';

/// One appointment right: who holds it, for which permission, over which area.
/// A null [regionId] is the whole country.
class _AppointmentRight {
  const _AppointmentRight({
    required this.adminId,
    required this.permission,
    required this.regionId,
    required this.adminName,
    required this.regionName,
  });

  final String adminId;
  final String permission;
  final String? regionId;
  final String adminName;
  final String regionName;
}

class _AdminOption {
  const _AdminOption(this.id, this.name);

  final String id;
  final String name;
}

/// Owner-only screen for appointment rights (744).
///
/// An appointment right is the owner's permission for one admin to pass one
/// permission on inside one area. Only the owner writes it, it never
/// transfers, and it is the only way a delegate can hold a finance code
/// (744 G4 + R1) or hand a permission to somebody below them.
///
/// The page is a plain owner tool: the list of rights, a grant flow and a
/// revoke. Every write is the owner-only RPC; the server refuses anyone else,
/// so this page is display plus a call.
class AdminAppointmentRightsPage extends ConsumerStatefulWidget {
  const AdminAppointmentRightsPage({super.key});

  @override
  ConsumerState<AdminAppointmentRightsPage> createState() =>
      _AdminAppointmentRightsPageState();
}

class _AdminAppointmentRightsPageState
    extends ConsumerState<AdminAppointmentRightsPage> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<_AppointmentRight> _rights = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = Supabase.instance.client;
      final List<dynamic> rows = await client
          .from('admin_appointment_grants')
          .select('admin_id, permission, region_id, granted_at')
          .order('granted_at', ascending: false);
      final adminIds = <String>{};
      final regionIds = <String>{};
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final adminId = map['admin_id']?.toString();
        if (adminId != null) adminIds.add(adminId);
        final regionId = map['region_id']?.toString();
        if (regionId != null) regionIds.add(regionId);
      }
      final adminNames = await _names('users', adminIds.toList());
      final regionNames = await _regionNames(regionIds.toList());
      final rights = <_AppointmentRight>[];
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final adminId = map['admin_id']?.toString() ?? '';
        final regionId = map['region_id']?.toString();
        rights.add(
          _AppointmentRight(
            adminId: adminId,
            permission: map['permission']?.toString() ?? '',
            regionId: regionId,
            adminName: adminNames[adminId] ?? adminId,
            regionName: regionId == null ? '' : (regionNames[regionId] ?? ''),
          ),
        );
      }
      if (!mounted) return;
      setState(() {
        _rights = rights;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = appErrorText(context, e);
        _loading = false;
      });
    }
  }

  Future<Map<String, String>> _names(String table, List<String> ids) async {
    if (ids.isEmpty) return const {};
    final List<dynamic> rows = await Supabase.instance.client
        .from(table)
        .select('id, full_name, email')
        .inFilter('id', ids);
    final out = <String, String>{};
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row as Map);
      final id = map['id']?.toString() ?? '';
      final name = (map['full_name'] as String?)?.trim() ?? '';
      out[id] = name.isEmpty ? (map['email']?.toString() ?? id) : name;
    }
    return out;
  }

  Future<Map<String, String>> _regionNames(List<String> ids) async {
    if (ids.isEmpty || !mounted) return const {};
    final List<dynamic> rows = await Supabase.instance.client
        .from('regions')
        .select('id, name_ar, name_en')
        .inFilter('id', ids);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final out = <String, String>{};
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row as Map);
      final id = map['id']?.toString() ?? '';
      final ar = map['name_ar']?.toString() ?? '';
      final en = map['name_en']?.toString() ?? '';
      out[id] = arabic ? (ar.isEmpty ? en : ar) : (en.isEmpty ? ar : en);
    }
    return out;
  }

  Future<void> _run(Future<dynamic> Function() action, String success) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(success)));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(appErrorText(context, e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _grant() async {
    final l10n = AppLocalizations.of(context);
    final admin = await _pickAdmin();
    if (admin == null || !mounted) return;
    final permission = await _pickPermission();
    if (permission == null || !mounted) return;
    final regionId = await _pickRegion();
    if (regionId == null || !mounted) return;
    await _run(
      () => Supabase.instance.client.rpc(
        'grant_appointment_right',
        params: {
          'p_admin_id': admin.id,
          'p_permission': permission,
          'p_region_id': regionId.isEmpty ? null : regionId,
        },
      ),
      l10n.appointmentGranted,
    );
  }

  Future<void> _revoke(_AppointmentRight right) async {
    final l10n = AppLocalizations.of(context);
    await _run(
      () => Supabase.instance.client.rpc(
        'revoke_appointment_right',
        params: {
          'p_admin_id': right.adminId,
          'p_permission': right.permission,
          'p_region_id': right.regionId,
        },
      ),
      l10n.appointmentRevoked,
    );
  }

  /// A person's name, falling back to the email when the name is blank.
  String _adminLabel(Map row) {
    final name = (row['full_name'] as String?)?.trim() ?? '';
    return name.isEmpty ? (row['email']?.toString() ?? '') : name;
  }

  Future<_AdminOption?> _pickAdmin() async {
    final l10n = AppLocalizations.of(context);
    List<_AdminOption> options;
    try {
      final List<dynamic> rows = await Supabase.instance.client
          .from('users')
          .select('id, full_name, email')
          .eq('role', 'admin')
          .order('full_name')
          .limit(200);
      options = [
        for (final row in rows)
          if (row is Map)
            _AdminOption(row['id']?.toString() ?? '', _adminLabel(row)),
      ];
    } catch (e) {
      if (!mounted) return null;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(appErrorText(context, e))));
      return null;
    }
    if (!mounted) return null;
    return showDialog<_AdminOption>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.appointmentPickAdmin),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
          child: options.isEmpty
              ? Center(child: Text(l10n.noResults))
              : ListView(
                  children: [
                    for (final option in options)
                      ListTile(
                        title: Text(option.name),
                        onTap: () => Navigator.of(ctx).pop(option),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.adminMgmtCancel),
          ),
        ],
      ),
    );
  }

  Future<String?> _pickPermission() {
    final l10n = AppLocalizations.of(context);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.appointmentPickPermission),
        content: SizedBox(
          width: double.maxFinite,
          height: 400,
          child: ListView(
            children: [
              for (final code in kAdminPermissionCodes)
                ListTile(
                  title: Text(adminPermissionLabel(l10n, code)),
                  subtitle: isAppointmentPermission(code)
                      ? Text(l10n.permAppointmentRight)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(code),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.adminMgmtCancel),
          ),
        ],
      ),
    );
  }

  /// Empty string means "all of Egypt" (a null region on the right); null
  /// means the owner cancelled.
  Future<String?> _pickRegion() {
    final l10n = AppLocalizations.of(context);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.appointmentPickRegion),
        content: SizedBox(
          width: double.maxFinite,
          height: 420,
          child: RegionBrowser(
            onSelected: (region) => Navigator.of(ctx).pop(region.id),
            onAllSelected: () => Navigator.of(ctx).pop(''),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.adminMgmtCancel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appointmentRights),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading || _busy ? null : _load,
          ),
        ],
      ),
      body: !isOwner
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline_rounded, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      l10n.appointmentRights,
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.appointmentRightsOwnerOnly,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : _body(context, l10n, theme),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n, ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: Text(l10n.retry)),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Text(
            l10n.appointmentRightsIntro,
            style: theme.textTheme.bodySmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: FilledButton.icon(
            onPressed: _busy ? null : _grant,
            icon: const Icon(Icons.add_rounded),
            label: Text(l10n.appointmentGrantTitle),
          ),
        ),
        if (_rights.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                l10n.appointmentRightsEmpty,
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
        for (final right in _rights)
          Card(
            margin: const EdgeInsets.only(top: 8),
            child: ListTile(
              leading: Icon(
                isAppointmentPermission(right.permission)
                    ? Icons.verified_user_outlined
                    : Icons.badge_outlined,
              ),
              title: Text(
                '${right.adminName} - '
                '${adminPermissionLabel(l10n, right.permission)}',
              ),
              subtitle: Text(
                right.regionId == null
                    ? l10n.appointmentRegionAll
                    : right.regionName,
              ),
              trailing: TextButton(
                onPressed: _busy ? null : () => _revoke(right),
                child: Text(l10n.appointmentRevoke),
              ),
            ),
          ),
      ],
    );
  }
}
