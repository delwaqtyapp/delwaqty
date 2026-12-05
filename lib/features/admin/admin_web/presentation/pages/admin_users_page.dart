import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';

/// Live directory of every platform user (customers, merchants, drivers,
/// admins, owner). The sidebar "Users" entry previously opened the admin-tier
/// management list, which only ever shows admin accounts — an owner looking
/// for real users saw a tiny count and concluded the numbers were wrong.
class AdminUsersWebPage extends StatefulWidget {
  const AdminUsersWebPage({super.key});

  @override
  State<AdminUsersWebPage> createState() => _AdminUsersWebPageState();
}

class _AdminUsersWebPageState extends State<AdminUsersWebPage> {
  final _searchCtrl = TextEditingController();
  String _roleFilter = 'all';
  String _search = '';
  Timer? _searchDebounce;

  // F39: server-side search / filter / pagination (610
  // admin_list_users). The page used to download up to 1000 users'
  // email+phone and filter in Dart; now it pages 50 at a time.
  static const _pageSize = 50;
  List<Map<String, dynamic>> _users = [];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  static const _roles = ['all', 'customer', 'merchant', 'driver', 'admin'];

  bool get _hasMore => _users.length < _total;

  @override
  void initState() {
    super.initState();
    _loadUsers(reset: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadUsers({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _users = [];
        _total = 0;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final res = await Supabase.instance.client.rpc(
        'admin_list_users',
        params: {
          if (_search.isNotEmpty) 'p_search': _search,
          // The Admin chip means the whole admin tier; the RPC's
          // 'admin_tier' value matches it server-side.
          if (_roleFilter != 'all')
            'p_role': _roleFilter == 'admin' ? 'admin_tier' : _roleFilter,
          'p_limit': _pageSize,
          'p_offset': reset ? 0 : _users.length,
        },
      );
      if (!mounted) return;
      final map = res is Map ? Map<String, dynamic>.from(res) : {};
      if ((map['ok'] as bool? ?? false) != true) {
        setState(() {
          _loading = false;
          _loadingMore = false;
          _error = (map['code'] as String?) ?? 'error';
        });
        return;
      }
      final rows = ((map['users'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() {
        _loading = false;
        _loadingMore = false;
        _total = (map['total'] as num?)?.toInt() ?? 0;
        _users = reset ? rows : [..._users, ...rows];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = e;
      });
    }
  }

  void _refresh() => _loadUsers(reset: true);

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() => _search = value.trim());
      _loadUsers(reset: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Narrow phones get tighter padding so the header and content keep
    // usable width at large text scales.
    final padding = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 32.0;
    return Padding(
      padding: EdgeInsets.all(padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdminGlassHeader(
            title: l10n.adminUsersPage,
            subtitle: l10n.adminUsersPageSubtitle,
            icon: Icons.people_rounded,
            actions: [
              IconButton(
                tooltip: l10n.adminMgmtRefresh,
                onPressed: _refresh,
                icon: Icon(
                  Icons.refresh_rounded,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          GlassCard(
            padding: const EdgeInsets.all(AppSpacing.d12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          hintText: l10n.adminUsersSearchHint,
                          prefixIcon: const Icon(Icons.search_rounded),
                          filled: true,
                          fillColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainerLow,
                          border: OutlineInputBorder(
                            borderRadius: AppSpacing.borderRadiusSearch,
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in _roles)
                        ChoiceChip(
                          label: Text(_roleLabel(l10n, r)),
                          selected: _roleFilter == r,
                          selectedColor: AppColors.brandPurple.withValues(
                            alpha: 0.18,
                          ),
                          // Theme-based: ChoiceChip's labelStyle replaces
                          // the ambient style, so the bare token would drop
                          // Cairo (same trap as adminGlassAppBar).
                          labelStyle: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: _roleFilter == r
                                    ? AppColors.brandPurpleDeep
                                    : AppColors.textMuted,
                                fontWeight: FontWeight.w700,
                              ),
                          side: BorderSide(
                            color: _roleFilter == r
                                ? AppColors.brandPurple
                                : AppColors.borderSubtle,
                          ),
                          onSelected: (_) {
                            setState(() => _roleFilter = r);
                            _loadUsers(reset: true);
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Builder(
              builder: (context) {
                if (_loading) {
                  return AdminLoadingState(label: l10n.adminLoadingLiveStats);
                }
                if (_error != null) {
                  // Scrollable so a tall error state never overflows
                  // vertically on small screens.
                  return LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: AdminErrorState(
                          message: _error is String
                              ? _userListError(l10n, _error! as String)
                              : appErrorText(context, _error!),
                          onRetry: _refresh,
                        ),
                      ),
                    ),
                  );
                }
                if (_users.isEmpty) {
                  return Center(
                    child: Text(
                      l10n.noResults,
                      style: AppTextStyles.bodyMedium,
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () => _loadUsers(reset: true),
                  child: Column(
                    children: [
                      Expanded(
                        child: ListView.separated(
                          itemCount: _users.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, i) =>
                              _UserRow(user: _users[i], l10n: l10n),
                        ),
                      ),
                      if (_hasMore)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: OutlinedButton(
                            onPressed: _loadingMore
                                ? null
                                : () => _loadUsers(reset: false),
                            child: _loadingMore
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(l10n.loadMore),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _roleLabel(AppLocalizations l10n, String role) {
    switch (role) {
      case 'customer':
        return l10n.customer;
      case 'merchant':
        return l10n.merchant;
      case 'driver':
        return l10n.driver;
      case 'admin':
        return l10n.adminMgmtList;
      default:
        return l10n.all;
    }
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({required this.user, required this.l10n});

  final Map<String, dynamic> user;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final name = (user['full_name'] ?? user['email'] ?? '—').toString();
    final email = (user['email'] ?? '').toString();
    final phone = (user['phone'] ?? '').toString();
    final status = (user['account_status'] ?? 'active').toString();
    final role = (user['role'] ?? user['user_type'] ?? 'customer').toString();
    final roleKey = (user['role_key'] ?? '').toString();
    final shownRole = roleKey == 'owner' ? 'owner' : role;
    final created = DateTime.tryParse((user['created_at'] ?? '').toString());
    final initials = name.isNotEmpty
        ? name
              .trim()
              .substring(0, name.trim().length >= 2 ? 2 : 1)
              .toUpperCase()
        : '?';

    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.d12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
                  name,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (email.isNotEmpty) email,
                    if (phone.isNotEmpty) phone,
                    if (created != null)
                      '${l10n.joinedDate}: ${created.toLocal().toString().substring(0, 10)}',
                  ].join(' • '),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                // Chips wrap below so name and contact line keep the full width.
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AdminStatusChip(
                      label: shownRole,
                      color: AppColors.brandPurple,
                      icon: Icons.person_rounded,
                    ),
                    AdminStatusChip(
                      label: status == 'active' ? l10n.active : status,
                      color: status == 'active'
                          ? AppColors.successLight
                          : AppColors.errorLight,
                      icon: status == 'active'
                          ? Icons.check_circle_rounded
                          : Icons.cancel_rounded,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// F39: server list codes are not user-facing; map the known ones to
/// localized strings. Anything unknown is shown as-is (a code is still
/// more useful than a blank error).
String _userListError(AppLocalizations l10n, String code) {
  return switch (code) {
    'FORBIDDEN' => l10n.adminUsersListForbidden,
    'INVALID_ROLE' => l10n.adminUsersInvalidRole,
    _ => code,
  };
}
