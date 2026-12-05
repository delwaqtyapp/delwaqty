import 'dart:async';

import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart'
    show adminIsOwnerProvider;
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/admin_management/domain/entities/admin_account.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/features/admin_management/presentation/widgets/admin_role_label.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';

class AdminManagementListPage extends ConsumerStatefulWidget {
  const AdminManagementListPage({super.key});

  @override
  ConsumerState<AdminManagementListPage> createState() =>
      _AdminManagementListPageState();
}

class _AdminManagementListPageState
    extends ConsumerState<AdminManagementListPage> {
  final _searchCtrl = TextEditingController();
  AdminRole? _roleFilter;
  String? _statusFilter;
  String? _regionFilter;
  String _sort = 'createdAt';
  int _page = 0;
  static const int _pageSize = 20;

  // L5: the search runs on the server (610 get_all_admins p_search).
  // Typing only restarts the debounce; the provider query changes once
  // the user pauses, so one keystroke burst is one RPC.
  Timer? _searchDebounce;
  String _debouncedQuery = '';

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() {
        _debouncedQuery = value.trim();
        _page = 0;
      });
    });
  }

  List<AdminAccount> _applyFilters(List<AdminAccount> all) {
    final list = all.where((a) {
      // M7: compare the mapped role, not the raw db string -- the server
      // returns super_admin / country_admin / ... and fromDb folds
      // super_admin into owner.
      if (_roleFilter != null && AdminRole.fromDb(a.role) != _roleFilter) {
        return false;
      }
      if (_statusFilter == 'active' && !a.isActive) return false;
      if (_statusFilter == 'inactive' && a.isActive) return false;
      if (_regionFilter != null && a.regionName != _regionFilter) return false;
      // The text query is server-side once debounced; the client-side
      // haystack only applies while the query is empty (full list).
      if (_debouncedQuery.isEmpty) {
        final q = _searchCtrl.text.trim().toLowerCase();
        if (q.isNotEmpty) {
          final hay = '${a.fullName ?? ''} ${a.email} ${a.regionName ?? ''}'
              .toLowerCase();
          if (!hay.contains(q)) return false;
        }
      }
      return true;
    }).toList();

    list.sort((a, b) {
      switch (_sort) {
        case 'name':
          return (a.fullName ?? a.email).compareTo(b.fullName ?? b.email);
        case 'role':
          return a.role.compareTo(b.role);
        case 'createdAt':
        default:
          final ta = a.createdAt;
          final tb = b.createdAt;
          if (ta == null && tb == null) return 0;
          if (ta == null) return 1;
          if (tb == null) return -1;
          return tb.compareTo(ta);
      }
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    // L5: rows come from the debounced server search; the region filter
    // options still come from the full roster so searching never hides
    // a region.
    final asyncAdmins = ref.watch(adminsSearchProvider(_debouncedQuery));
    final regions = ref
        .watch(adminsListProvider)
        .maybeWhen(
          data: (list) => {
            for (final a in list)
              if (a.regionName != null) a.regionName!,
          }.toList(),
          orElse: () => <String>[],
        );

    // 649: the server refuses a create without ADMIN_CREATE. The entry point
    // follows the same rule, so a delegate is never offered a button the RPC
    // will reject. Fail closed while either check is still loading.
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final perms =
        ref.watch(myAdminPermissionsProvider).value ?? const <String>{};
    final canCreateAdmin = isOwner || perms.contains('ADMIN_CREATE');

    return Scaffold(
      appBar: adminGlassAppBar(
        context,
        title: loc.adminMgmtList,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: loc.adminMgmtRefresh,
            onPressed: () {
              ref.invalidate(adminsListProvider);
              ref.invalidate(adminsSearchProvider);
            },
          ),
          if (canCreateAdmin)
            IconButton(
              icon: const Icon(Icons.person_add),
              tooltip: loc.adminMgmtCreate,
              onPressed: () => _openCreateDialog(context, ref),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: GlassCard(
              padding: const EdgeInsets.all(AppSpacing.d12),
              child: LayoutBuilder(
                builder: (context, filterConstraints) {
                  // Two filter columns on narrow screens so the filter
                  // block stays compact and the rows below keep room.
                  final narrow = filterConstraints.maxWidth < 480;
                  final searchWidth = narrow
                      ? filterConstraints.maxWidth
                      : 260.0;
                  final dropWidth = narrow
                      ? (filterConstraints.maxWidth - 12) / 2
                      : 150.0;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      SizedBox(
                        width: searchWidth,
                        child: TextField(
                          controller: _searchCtrl,
                          decoration: InputDecoration(
                            hintText: loc.adminMgmtSearch,
                            prefixIcon: const Icon(Icons.search),
                            border: OutlineInputBorder(
                              borderRadius: AppSpacing.borderRadiusSearch,
                            ),
                            filled: true,
                            fillColor: Theme.of(context)
                                .colorScheme
                                .surfaceContainerLow,
                          ),
                          onChanged: _onSearchChanged,
                        ),
                      ),
                      // Bounded, expanded dropdowns so the filter row wraps
                      // cleanly on narrow screens.
                      SizedBox(
                        width: dropWidth,
                        child: DropdownButtonFormField<AdminRole?>(
                          initialValue: _roleFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          hint: Text(loc.adminMgmtFilterRole),
                          items: [
                            DropdownMenuItem(child: Text(loc.adminMgmtAll)),
                            // M7: the full server vocabulary, not just
                            // owner/admin.
                            for (final role in AdminRole.values)
                              DropdownMenuItem(
                                value: role,
                                child: Text(adminRoleLabel(loc, role.toDb())),
                              ),
                          ],
                          onChanged: (v) => setState(() => _roleFilter = v),
                        ),
                      ),
                      SizedBox(
                        width: dropWidth,
                        child: DropdownButtonFormField<String?>(
                          initialValue: _statusFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          hint: Text(loc.adminMgmtFilterStatus),
                          items: [
                            DropdownMenuItem(child: Text(loc.adminMgmtAll)),
                            DropdownMenuItem(
                              value: 'active',
                              child: Text(loc.adminMgmtStatusActive),
                            ),
                            DropdownMenuItem(
                              value: 'inactive',
                              child: Text(loc.adminMgmtStatusInactive),
                            ),
                          ],
                          onChanged: (v) => setState(() => _statusFilter = v),
                        ),
                      ),
                      SizedBox(
                        width: dropWidth,
                        child: DropdownButtonFormField<String?>(
                          initialValue: _regionFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          hint: Text(loc.adminMgmtFilterRegion),
                          items: [
                            DropdownMenuItem(child: Text(loc.adminMgmtAll)),
                            for (final r in regions)
                              DropdownMenuItem(value: r, child: Text(r)),
                          ],
                          onChanged: (v) => setState(() => _regionFilter = v),
                        ),
                      ),
                      SizedBox(
                        width: dropWidth,
                        child: DropdownButtonFormField<String>(
                          initialValue: _sort,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'createdAt',
                              child: Text(loc.adminMgmtSortCreated),
                            ),
                            DropdownMenuItem(
                              value: 'name',
                              child: Text(loc.adminMgmtSortName),
                            ),
                            DropdownMenuItem(
                              value: 'role',
                              child: Text(loc.adminMgmtSortRole),
                            ),
                          ],
                          onChanged: (v) => setState(() => _sort = v!),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          Expanded(
            child: asyncAdmins.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Text(
                  loc.adminMgmtFailed,
                  style: AppTextStyles.bodyMedium,
                ),
              ),
              data: (all) {
                final filtered = _applyFilters(all);
                if (filtered.isEmpty) {
                  return Center(
                    child: Text(
                      loc.adminMgmtNoAdmins,
                      style: AppTextStyles.bodyMedium,
                    ),
                  );
                }
                final pageCount = (filtered.length / _pageSize).ceil();
                if (_page >= pageCount) _page = pageCount - 1;
                final start = _page * _pageSize;
                final end = (start + _pageSize).clamp(0, filtered.length);
                final pageItems = filtered.sublist(start, end);
                return Column(
                  children: [
                    if (all.length >= 200)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(
                          loc.adminMgmtListCapHint,
                          style: AppTextStyles.bodySmall,
                        ),
                      ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: pageItems.length,
                        itemBuilder: (context, i) {
                          final a = pageItems[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _AdminRow(
                              account: a,
                              onTap: () {
                                if (a.id.isNotEmpty) {
                                  context.push('/admin/admins/${a.id}');
                                }
                              },
                            ),
                          );
                        },
                      ),
                    ),
                    _Pager(
                      page: _page,
                      pageCount: pageCount,
                      total: filtered.length,
                      onPrev: () => setState(
                        () => _page = (_page - 1).clamp(0, pageCount - 1),
                      ),
                      onNext: () => setState(
                        () => _page = (_page + 1).clamp(0, pageCount - 1),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminRow extends StatelessWidget {
  const _AdminRow({required this.account, required this.onTap});

  final AdminAccount account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final initials =
        (account.fullName?.isNotEmpty == true
                ? account.fullName!
                : account.email)
            .trim()
            .characters
            .take(2)
            .join()
            .toUpperCase();
    final roleLabel = adminRoleLabel(loc, account.role);
    // Name keeps the full width; role/status chips move to their own
    // wrapped line under the subtitle.
    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.d12),
      child: InkWell(
        onTap: onTap,
        borderRadius: AppSpacing.borderRadiusCard,
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: AppColors.brandPurple.withValues(alpha: 0.12),
              child: Text(
                initials,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.brandPurple,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.d12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.fullName ?? account.email,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${account.email} • ${loc.adminMgmtRegion}: ${account.regionName ?? loc.adminMgmtUnknown}',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textMuted,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      AdminStatusChip(
                        label: roleLabel,
                        color: AppColors.brandPurple,
                        icon: Icons.admin_panel_settings_rounded,
                      ),
                      AdminStatusChip(
                        label: account.isActive
                            ? loc.adminMgmtStatusActive
                            : loc.adminMgmtStatusInactive,
                        color: account.isActive
                            ? AppColors.successLight
                            : AppColors.errorLight,
                        icon: account.isActive
                            ? Icons.check_circle_rounded
                            : Icons.pause_circle_rounded,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_left, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}

class _Pager extends StatelessWidget {
  const _Pager({
    required this.page,
    required this.pageCount,
    required this.total,
    required this.onPrev,
    required this.onNext,
  });

  final int page;
  final int pageCount;
  final int total;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: loc.previous,
            onPressed: page > 0 ? onPrev : null,
            icon: const Icon(Icons.navigate_before),
          ),
          Text(
            '${loc.adminMgmtPage} ${page + 1} / $pageCount  •  $total',
            style: AppTextStyles.bodyMedium,
          ),
          IconButton(
            tooltip: loc.next,
            onPressed: page < pageCount - 1 ? onNext : null,
            icon: const Icon(Icons.navigate_next),
          ),
        ],
      ),
    );
  }
}

// ─── Create Admin dialog (Edge Function boundary) ─────────────────────────

Future<void> _openCreateDialog(BuildContext context, WidgetRef ref) async {
  final loc = AppLocalizations.of(context);
  final emailCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  String? supervisorId;
  String? regionId;
  String? selectedRegionName;
  final formKey = GlobalKey<FormState>();
  final adminsFuture = ref.read(adminsListProvider.future);

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
        title: Text(loc.adminMgmtCreateTitle),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      context.go('/admin/members');
                    },
                    icon: const Icon(Icons.person_search_rounded, size: 18),
                    label: Text('${loc.search} • ${loc.adminMembers}'),
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: nameCtrl,
                  decoration: InputDecoration(labelText: loc.adminMgmtFullName),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? loc.adminMgmtFullNameRequired
                      : null,
                ),
                TextFormField(
                  controller: emailCtrl,
                  decoration: InputDecoration(labelText: loc.adminMgmtEmail),
                  validator: (v) => (v == null || !v.contains('@'))
                      ? loc.adminMgmtEmailInvalid
                      : null,
                ),
                TextFormField(
                  controller: passCtrl,
                  decoration: InputDecoration(labelText: loc.adminMgmtPassword),
                  obscureText: true,
                  validator: (v) => (v == null || v.length < 8)
                      ? loc.adminMgmtPasswordHint
                      : null,
                ),
                FutureBuilder<List<AdminAccount>>(
                  future: adminsFuture,
                  builder: (c, snap) {
                    final hasError = snap.hasError;
                    final isLoading =
                        snap.connectionState == ConnectionState.waiting;
                    final admins = snap.data ?? [];
                    return DropdownButtonFormField<String?>(
                      initialValue: supervisorId,
                      decoration: InputDecoration(
                        labelText: loc.adminMgmtSelectSupervisor,
                        helperText: hasError ? loc.error : null,
                        suffixIcon: isLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: Center(
                                  child: SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ),
                              )
                            : null,
                      ),
                      items: [
                        DropdownMenuItem(child: Text(loc.adminMgmtNone)),
                        for (final a in admins)
                          DropdownMenuItem(
                            value: a.id,
                            child: Text(a.fullName ?? a.email),
                          ),
                      ],
                      onChanged: (v) => supervisorId = v,
                    );
                  },
                ),
                const SizedBox(height: 12),
                RegionSelectorButton(
                  label: loc.adminMgmtSelectRegion,
                  selectedName: selectedRegionName,
                  onTap: () async {
                    final picked = await RegionPickerSheet.show(
                      ctx,
                      selectedRegionId: regionId,
                    );
                    if (picked != null && ctx.mounted) {
                      final lang = Localizations.localeOf(ctx).languageCode;
                      setSt(() {
                        regionId = picked.id;
                        selectedRegionName = picked.displayName(lang);
                      });
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(loc.adminMgmtCancel),
          ),
          FilledButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              try {
                await ref
                    .read(adminManagementRepositoryProvider)
                    .createAdmin(
                      email: emailCtrl.text.trim(),
                      password: passCtrl.text,
                      fullName: nameCtrl.text.trim(),
                      supervisorId: supervisorId,
                      regionId: regionId,
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
                ref.invalidate(adminsListProvider);
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showTrackedSnackBar(
                    SnackBar(content: Text(loc.adminMgmtCreateSuccess)),
                  );
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showTrackedSnackBar(
                    SnackBar(
                      content: Text(
                        isAdminOwnerOnlyError(e)
                            ? loc.adminOwnerOnly
                            : e.toString().toLowerCase().contains(
                                'admin_create has not been granted',
                              )
                            ? appErrorText(ctx, e)
                            : loc.adminMgmtFailed,
                      ),
                    ),
                  );
                }
              }
            },
            child: Text(loc.adminMgmtCreate),
          ),
        ],
      ),
    ),
  );
}
