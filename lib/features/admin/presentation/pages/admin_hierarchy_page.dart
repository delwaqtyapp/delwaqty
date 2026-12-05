import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/constants/app_constants.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';

import 'dart:async';

/// Admin hierarchy / appointment screen (SPEC §4 + §4A, mockup screen 3).
///
/// UI ONLY: the screen reflects the hierarchy rules, it does not enforce
/// them — the server (assign_admin_role / admin_assign_region_by_id and
/// the permission grants) stays the authority, and backend enforcement is
/// a separate gaps/DB follow-up. Never present this screen as enforcement.
///
/// What the UI reflects (D-71: the owner is the source of every
/// appointment permission; delegate granting only where the owner
/// explicitly granted that specific appointment permission):
/// - the appoint action is shown only to an appointer below the top of
///   the hierarchy who holds an appointment permission (owner, or an
///   explicit ADMIN_CREATE / ADMIN_ROLE_ASSIGN grant — see
///   docs/ADMIN_PERMISSIONS.md: creating or promoting admins needs an
///   explicit owner grant, and role changes need ADMIN_ROLE_ASSIGN);
///   anyone without it sees no appointment action at all;
/// - the role dropdown offers ONLY levels below the appointer
///   ([AdminRole.canAssignRole]); same-level and above-level roles are
///   not offered in the appoint dialog, and are disabled (greyed, not
///   selectable) in the edit-role dialog;
/// - finance-admin permission is never offered here: it comes from
///   Settings, not by code (D-63 mechanism), and there is no finance
///   role in [AdminRole] — the dialog offers region levels only;
/// - the UI never offers the appointer's own permissions to the
///   appointee: this screen assigns a role + a region only, never a
///   permission code.
class AdminHierarchyPage extends ConsumerStatefulWidget {
  const AdminHierarchyPage({super.key});

  @override
  ConsumerState<AdminHierarchyPage> createState() => _AdminHierarchyPageState();
}

class _AdminHierarchyPageState extends ConsumerState<AdminHierarchyPage> {
  List<Map<String, dynamic>> _admins = [];
  bool _isLoading = true;
  AdminRole? _currentRole;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final client = Supabase.instance.client;
      final email = client.auth.currentUser?.email ?? '';
      final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;

      final profileResult = await client.rpc(
        'get_admin_profile',
        params: {'p_email': email},
      );

      final profile = (profileResult as Map<String, dynamic>?) ?? {};
      _currentRole = isOwner
          ? AdminRole.owner
          : AdminRole.fromDb(profile['role'] as String?);

      final adminsResult = await client.rpc('get_all_admins');
      final admins =
          (adminsResult as List<dynamic>?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          [];

      if (mounted) {
        setState(() {
          _admins = admins;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // Appointment gate (§4 + D-71): below the top of the hierarchy AND
    // holding an appointment permission. The owner always passes; a
    // delegate needs an explicit ADMIN_CREATE or ADMIN_ROLE_ASSIGN grant.
    // Fail closed while either check is still loading.
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final perms =
        ref.watch(myAdminPermissionsProvider).value ?? const <String>{};
    final canAppoint =
        _currentRole != null &&
        _currentRole!.hierarchyLevel < 4 &&
        (isOwner ||
            perms.contains('ADMIN_CREATE') ||
            perms.contains('ADMIN_ROLE_ASSIGN'));

    return Scaffold(
      appBar: adminGlassAppBar(
        context,
        title: l10n.permissionDelegation,
        actions: [
          if (canAppoint)
            IconButton(
              tooltip: l10n.assignSubAdmin,
              icon: const Icon(Icons.person_add_rounded),
              onPressed: () => _showAssignDialog(l10n),
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _admins.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const GenieArt(
                    kind: GenieKind.adminUsers,
                    size: 64,
                    artSize: 89,
                  ),
                  const SizedBox(height: 16),
                  Text(l10n.noAdmins, style: AppTextStyles.bodyMedium),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _admins.length,
              itemBuilder: (context, index) {
                final admin = _admins[index];
                return AnimatedFadeIn(
                  delay: Duration(milliseconds: index * 50),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildAdminCard(admin, l10n),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildAdminCard(Map<String, dynamic> admin, AppLocalizations l10n) {
    final email = admin['email'] as String? ?? '';
    final role = admin['role'] as String? ?? 'admin';
    final regionName = admin['region_name'] as String?;
    final isActive = admin['is_active'] as bool? ?? true;
    final isOwner = email == AppConstants.ownerEmail;
    final adminRole = AdminRole.fromDb(role);

    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.d16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.d8),
                decoration: BoxDecoration(
                  color:
                      (isOwner
                              ? AppColors.brandGold
                              : isActive
                              ? AppColors.brandPurple
                              : AppColors.textMuted)
                          .withValues(alpha: 0.12),
                  borderRadius: AppSpacing.borderRadiusMd,
                ),
                child: Icon(
                  isOwner
                      ? Icons.star_rounded
                      : Icons.admin_panel_settings_rounded,
                  color: isOwner
                      ? AppColors.brandGold
                      : isActive
                      ? AppColors.brandPurple
                      : AppColors.textMuted,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      email,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isOwner
                          ? l10n.ownerFullAccess
                          : _roleDisplayName(role, l10n),
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  AdminStatusChip(
                    label: _roleDisplayName(role, l10n),
                    color: isOwner
                        ? AppColors.brandGold
                        : AppColors.brandPurple,
                    icon: isOwner
                        ? Icons.star_rounded
                        : Icons.admin_panel_settings_rounded,
                  ),
                  if (!isActive)
                    AdminStatusChip(
                      label: l10n.suspended,
                      color: AppColors.errorLight,
                      icon: Icons.pause_circle_rounded,
                    ),
                ],
              ),
            ],
          ),
          if (regionName != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.location_on_rounded,
                  size: 16,
                  color: AppColors.brandPurple,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    regionName,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          if (!isOwner &&
              _currentRole != null &&
              _canManageAdmin(adminRole)) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _showEditRoleDialog(admin, l10n),
                    icon: const Icon(Icons.edit_rounded, size: 16),
                    label: Text(l10n.adminRole),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _showAssignRegionDialog(admin, l10n),
                    icon: const Icon(Icons.location_on_rounded, size: 16),
                    label: Text(l10n.assignRegion),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  bool _canManageAdmin(AdminRole targetRole) {
    if (_currentRole == null) return false;
    return _currentRole!.canAssignRole(targetRole);
  }

  /// Roles the appointer may offer in the appoint dialog: levels below
  /// him only — never his own level, never above. The generic `admin`
  /// role is not an appointment target (mockup screen 3: supervisor
  /// appoints finance / region / center / village under him).
  List<AdminRole> get _appointableRoles {
    final appointer = _currentRole;
    if (appointer == null) return const [];
    return AdminRole.values
        .where(
          (r) =>
              r != AdminRole.owner &&
              r != AdminRole.admin &&
              appointer.canAssignRole(r),
        )
        .toList();
  }

  void _showAssignDialog(AppLocalizations l10n) {
    final emailController = TextEditingController();
    final searchController = TextEditingController();
    AdminRole selectedRole = AdminRole.villageAdmin;
    String? selectedRegionId;
    String? selectedRegionName;
    String? selectedMemberId;
    String? selectedMemberName;
    List<Map<String, dynamic>> searchResults = const [];
    bool isSearching = false;
    bool initializedSearch = false;
    Timer? debounce;

    // The appoint dialog offers below-only roles. If the appointer has
    // nothing below him (cannot happen while the appoint action is
    // shown, which requires a level under 4) there is nothing to offer.
    final appointable = _appointableRoles;
    if (appointable.isEmpty) return;
    if (!appointable.contains(selectedRole)) {
      selectedRole = appointable.last;
    }

    Future<void> runMemberSearch(
      String query,
      void Function(void Function()) setDialogState,
    ) async {
      setDialogState(() => isSearching = true);
      try {
        final client = Supabase.instance.client;
        final q = query.trim();
        var req = client
            .from('users')
            .select('id, full_name, email, phone, role');
        if (q.isNotEmpty) {
          req = req.or(
            'full_name.ilike.%$q%,email.ilike.%$q%,phone.ilike.%$q%',
          );
        }
        final rows = await req.limit(15);
        setDialogState(() {
          searchResults = (rows as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          isSearching = false;
        });
      } catch (_) {
        setDialogState(() => isSearching = false);
      }
    }

    showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            if (!initializedSearch) {
              initializedSearch = true;
              Future.microtask(() => runMemberSearch('', setDialogState));
            }
            final lang = Localizations.localeOf(ctx).languageCode;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: AppSpacing.borderRadiusDialog,
              ),
              title: Text(l10n.assignSubAdmin),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: searchController,
                        decoration: InputDecoration(
                          labelText:
                              '${l10n.search} (${l10n.nameLabel} / ${l10n.phone})',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded),
                                  onPressed: () {
                                    searchController.clear();
                                    runMemberSearch('', setDialogState);
                                  },
                                )
                              : null,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (val) {
                          debounce?.cancel();
                          debounce = Timer(
                            const Duration(milliseconds: 280),
                            () => runMemberSearch(val, setDialogState),
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      if (isSearching)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: LinearProgressIndicator(),
                        )
                      else if (searchResults.isNotEmpty)
                        Container(
                          constraints: const BoxConstraints(maxHeight: 160),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Theme.of(ctx).colorScheme.outlineVariant
                                  .withValues(alpha: 0.5),
                            ),
                            borderRadius: AppSpacing.borderRadiusLg,
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: searchResults.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final m = searchResults[index];
                              final id = m['id'] as String? ?? '';
                              final name =
                                  (m['full_name'] as String?)?.trim() ?? '';
                              final email =
                                  (m['email'] as String?)?.trim() ?? '';
                              final phone =
                                  (m['phone'] as String?)?.trim() ?? '';
                              final isSelected = selectedMemberId == id;
                              return ListTile(
                                dense: true,
                                selected: isSelected,
                                leading: const Icon(
                                  Icons.person_outline_rounded,
                                  size: 20,
                                ),
                                title: Text(
                                  name.isNotEmpty
                                      ? name
                                      : (email.isNotEmpty ? email : phone),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  [
                                    if (email.isNotEmpty) email,
                                    if (phone.isNotEmpty) phone,
                                  ].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () {
                                  setDialogState(() {
                                    selectedMemberId = id;
                                    selectedMemberName = name.isNotEmpty
                                        ? name
                                        : (email.isNotEmpty ? email : id);
                                    emailController.text = email.isNotEmpty
                                        ? email
                                        : id;
                                  });
                                },
                              );
                            },
                          ),
                        ),
                      if (selectedMemberName != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          '${l10n.adminMembers}: $selectedMemberName',
                          style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(ctx).colorScheme.primary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: emailController,
                        decoration: InputDecoration(
                          labelText: l10n.adminMgmtEmail,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<AdminRole>(
                        initialValue: selectedRole,
                        decoration: InputDecoration(
                          labelText: l10n.adminRole,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: appointable
                            .map(
                              (r) => DropdownMenuItem(
                                value: r,
                                child: Text(_roleDisplayName(r.toDb(), l10n)),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setDialogState(() => selectedRole = v);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await RegionPickerSheet.show(
                            ctx,
                            selectedRegionId: selectedRegionId,
                          );
                          if (picked != null && ctx.mounted) {
                            setDialogState(() {
                              selectedRegionId = picked.id;
                              selectedRegionName = picked.displayName(lang);
                            });
                          }
                        },
                        icon: const Icon(Icons.location_on_rounded, size: 18),
                        label: Text(
                          selectedRegionName ?? l10n.assignRegion,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop({
                      'email': emailController.text.trim(),
                      'member_id': selectedMemberId,
                      'role': selectedRole.toDb(),
                      'region_id': selectedRegionId,
                      'region_name': selectedRegionName,
                    });
                  },
                  child: Text(l10n.assignSubAdmin),
                ),
              ],
            );
          },
        );
      },
    ).then((result) async {
      debounce?.cancel();
      if (result == null) return;
      final identifier = (result['email'] as String?)?.trim() ?? '';
      if (identifier.isEmpty) return;

      try {
        final client = Supabase.instance.client;
        await client.rpc(
          'assign_admin_role',
          params: {'p_email': identifier, 'p_role': result['role']},
        );

        final regionId = result['region_id'] as String?;
        final regionName = result['region_name'] as String?;
        if (regionId != null && regionId.isNotEmpty) {
          try {
            await client.rpc(
              'admin_assign_region_by_id',
              params: {'p_email': identifier, 'p_region_id': regionId},
            );
          } on PostgrestException {
            if (regionName != null && regionName.isNotEmpty) {
              await client.rpc(
                'assign_admin_region',
                params: {'p_email': identifier, 'p_region': regionName},
              );
            }
          }
        }

        if (mounted) {
          ScaffoldMessenger.of(context)
              .showTrackedSnackBar(SnackBar(content: Text(l10n.adminAssigned)));
          unawaited(_loadData());
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(content: Text(adminActionErrorText(context, e))),
          );
        }
      }
    });
  }

  void _showEditRoleDialog(Map<String, dynamic> admin, AppLocalizations l10n) {
    final email = admin['email'] as String;
    final currentRole = AdminRole.fromDb(admin['role'] as String?);
    final appointer = _currentRole;

    showDialog(
      context: context,
      builder: (ctx) {
        AdminRole selectedRole = currentRole;

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: AppSpacing.borderRadiusDialog,
              ),
              title: Text('${l10n.adminRole}: $email'),
              content: DropdownButtonFormField<AdminRole>(
                initialValue: selectedRole,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                // Same-level and above-level roles stay visible but
                // disabled: the appointer can see the hierarchy, he just
                // cannot promote anyone into a level at or above his own.
                // The target's own current role stays selectable so the
                // dialog never opens on an impossible value.
                items: AdminRole.values
                    .where((r) => r != AdminRole.owner)
                    .map(
                      (r) => DropdownMenuItem(
                        value: r,
                        enabled:
                            appointer == null ||
                            appointer.canAssignRole(r) ||
                            r == currentRole,
                        child: Text(_roleDisplayName(r.toDb(), l10n)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedRole = v);
                },
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop(selectedRole.toDb());
                  },
                  child: Text(l10n.save),
                ),
              ],
            );
          },
        );
      },
    ).then((newRole) async {
      if (newRole == null) return;
      try {
        final client = Supabase.instance.client;
        await client.rpc(
          'assign_admin_role',
          params: {'p_email': email, 'p_role': newRole},
        );
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showTrackedSnackBar(SnackBar(content: Text(l10n.roleUpdated)));
          unawaited(_loadData());
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(content: Text(adminActionErrorText(context, e))),
          );
        }
      }
    });
  }

  Future<void> _showAssignRegionDialog(
    Map<String, dynamic> admin,
    AppLocalizations l10n,
  ) async {
    final email = admin['email'] as String;
    final region = await RegionPickerSheet.show(
      context,
      selectedRegionId: admin['region_id'] as String?,
    );
    if (region == null || !mounted) return;

    try {
      final client = Supabase.instance.client;
      try {
        await client.rpc(
          'admin_assign_region_by_id',
          params: {'p_email': email, 'p_region_id': region.id},
        );
      } on PostgrestException catch (e) {
        if (e.code != 'PGRST202') rethrow;
        await client.rpc(
          'assign_admin_region',
          params: {'p_email': email, 'p_region': region.nameAr},
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showTrackedSnackBar(SnackBar(content: Text(l10n.regionSaved)));
        unawaited(_loadData());
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(adminActionErrorText(context, e))),
        );
      }
    }
  }

  String _roleDisplayName(String role, AppLocalizations l10n) => switch (role) {
    'country_admin' => l10n.countryAdmin,
    'governorate_admin' => l10n.governorateAdmin,
    'center_admin' => l10n.centerAdmin,
    'village_admin' => l10n.villageAdmin,
    _ => l10n.adminRole,
  };
}
