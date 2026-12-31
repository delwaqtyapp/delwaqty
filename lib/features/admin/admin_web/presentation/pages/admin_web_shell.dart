import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_categories_page.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_overview_page.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_region_scope_page.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_role_matrix_page.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_users_page.dart';
import 'package:delwaqty/features/admin_management/presentation/pages/admin_management_list_page.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_verifications_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// 1433: which web section a viewer may open, in the rule the server applies.
///
/// Admin Management (2) is `get_all_admins`, which opens with
/// `_is_country_admin_uid` - owner or a descendants assignment on a top-level
/// region. Region Scope (5) is owner-only: 534 made every region-assignment
/// write owner-only and its trigger refuses non-owner writes at the table, so
/// a non-owner page would be a read-only view of something they cannot change.
///
/// `null` means the lookup has NOT RESOLVED YET - loading, or it failed. That
/// is the only state that shows everything, and it costs a moment of visible
/// nav while the first read is in flight.
///
/// A loaded answer with a missing field is a refusal, not an unknown: the
/// provider maps anything other than a literal true to false (see
/// adminAuthorityFrom). Defaulting to "show" on an unknown answer is what made
/// this gate pass for every admin once already, while its comment claimed it
/// was gating.
bool adminWebSectionVisible({
  required int index,
  required bool? isOwner,
  required bool? isCountryAdmin,
  required Set<String>? permissions,
}) {
  if (isOwner == null || isCountryAdmin == null || permissions == null) {
    return true;
  }
  if (isOwner) return true;
  return switch (index) {
    1 => permissions.contains('MEMBER_VIEW'),
    2 => isCountryAdmin,
    5 => false,
    _ => true,
  };
}

class AdminWebShell extends ConsumerStatefulWidget {
  const AdminWebShell({super.key});

  @override
  ConsumerState<AdminWebShell> createState() => _AdminWebShellState();
}

class _AdminWebShellState extends ConsumerState<AdminWebShell> {
  int _selectedIndex = 0;

  final _pages = const [
    AdminOverviewPage(),
    AdminUsersWebPage(),
    AdminManagementListPage(),
    AdminVerificationsWebPage(),
    AdminCategoriesPage(),
    AdminRegionScopePage(),
    AdminRoleMatrixPage(),
  ];

  List<(IconData, String)> _getNavItems(AppLocalizations l10n) => [
    (Icons.dashboard_rounded, l10n.adminCommandCenter),
    (Icons.people_rounded, l10n.adminUsersPage),
    (Icons.admin_panel_settings_rounded, l10n.adminMgmtList),
    (Icons.verified_rounded, l10n.adminVerifications),
    (Icons.category_rounded, l10n.menuCategories),
    (Icons.location_city_rounded, l10n.adminMgmtRegion),
    (Icons.rule_rounded, l10n.rolesMatrixTitle),
  ];

  /// UI only: hides sections an admin has no authority for. The server
  /// (RLS / SECURITY DEFINER RPCs) stays the authority. While the owner or
  /// permission lookup is loading or failed, nothing is hidden (fail open
  /// on the UI, never on the server) so the owner is never locked out.
  List<int> _visibleIndices() {
    final authority = ref.watch(myAdminAuthorityProvider).value;
    final perms = ref.watch(myAdminPermissionsProvider).value;
    return [
      for (var i = 0; i < _pages.length; i++)
        if (adminWebSectionVisible(
          index: i,
          isOwner: authority?.isOwner,
          isCountryAdmin: authority?.isCountryAdmin,
          permissions: perms,
        ))
          i,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final allNav = _getNavItems(l10n);
    final visible = _visibleIndices();
    if (!visible.contains(_selectedIndex)) _selectedIndex = 0;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final rail = constraints.maxWidth < 880;
          return Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: rail ? 76 : 240,
                decoration: BoxDecoration(
                  color: AppColors.textPrimary,
                  border: Border(
                    bottom: BorderSide(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      height: 72,
                      padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 20),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  AppColors.brandPurple,
                                  AppColors.brandCyan,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Center(
                              child: Text(
                                'D',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                          ),
                          if (!rail) ...[
                            const SizedBox(width: 12),
                            const Flexible(
                              child: Text(
                                'Delwaqty Admin',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Divider(color: Colors.white12, height: 1),
                    const SizedBox(height: 8),
                    for (final i in visible)
                      _NavItem(
                        icon: allNav[i].$1,
                        label: allNav[i].$2,
                        showLabel: !rail,
                        selected: _selectedIndex == i,
                        onTap: () => setState(() => _selectedIndex = i),
                      ),
                    const Spacer(),
                    if (rail) const SizedBox(height: 16),
                    if (!rail)
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Divider(color: Colors.white12, height: 1),
                      ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 16),
                      child: _NavItem(
                        icon: Icons.logout_rounded,
                        label: l10n.logout,
                        showLabel: !rail,
                        selected: false,
                        onTap: () => Supabase.instance.client.auth.signOut(),
                      ),
                    ),
                    if (!rail)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Delwaqty v1.0',
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: IndexedStack(index: _selectedIndex, children: _pages),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.showLabel,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool showLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: Tooltip(
          message: selected ? label : label,
          waitDuration: const Duration(milliseconds: 400),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              width: showLabel ? double.infinity : null,
              padding: EdgeInsets.symmetric(
                horizontal: showLabel ? 16 : 0,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.brandPurple.withValues(alpha: 0.2)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    icon,
                    color: selected ? AppColors.brandViolet : Colors.white54,
                    size: 20,
                  ),
                  if (showLabel) ...[
                    const SizedBox(width: 12),
                    Text(
                      label,
                      style: TextStyle(
                        color: selected ? Colors.white : Colors.white54,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
