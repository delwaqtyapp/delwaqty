import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_categories_page.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_overview_page.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_region_scope_page.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_role_matrix_page.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_users_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin_management/presentation/pages/admin_management_list_page.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_verifications_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';

/// Web admin shell: the navigation rail is a floating glass panel
/// (GlassCard radius 24, detached from the screen edge) with the
/// brand-purple gradient active state — the same shell language as the
/// mobile admin sidebar. Same pages, same permission visibility, same
/// routes; presentation only.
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

  /// UI only: hides sections an admin has no permission for. The server
  /// (RLS / SECURITY DEFINER RPCs) stays the authority. While the owner or
  /// permission lookup is loading or failed, nothing is hidden (fail open
  /// on the UI, never on the server) so the owner is never locked out.
  List<int> _visibleIndices() {
    final isOwner = ref.watch(adminIsOwnerProvider).value;
    final perms = ref.watch(myAdminPermissionsProvider).value;
    if (isOwner == null || isOwner || perms == null) {
      return [for (var i = 0; i < _pages.length; i++) i];
    }
    bool any(bool Function(String) f) => perms.any(f);
    return [
      for (var i = 0; i < _pages.length; i++)
        if (switch (i) {
          1 => perms.contains('MEMBER_VIEW'),
          2 => any((p) => p.startsWith('ADMIN_')),
          5 => perms.contains('ADMIN_REGION_ASSIGN'),
          _ => true,
        })
          i,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final allNav = _getNavItems(l10n);
    final visible = _visibleIndices();
    if (!visible.contains(_selectedIndex)) _selectedIndex = 0;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final rail = constraints.maxWidth < 880;
          return Row(
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.d12),
                child: SizedBox(
                  width: rail ? 76 : 240,
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        Container(
                          height: 72,
                          padding: EdgeInsets.symmetric(
                            horizontal: rail ? 0 : 20,
                          ),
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
                                  borderRadius: AppSpacing.borderRadiusMd,
                                ),
                                child: Center(
                                  child: Text(
                                    'D',
                                    style: AppTextStyles.titleMedium.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                              if (!rail) ...[
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Text(
                                    'Delwaqty Admin',
                                    style: AppTextStyles.titleMedium.copyWith(
                                      color: scheme.onSurface,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Divider(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                          height: 1,
                        ),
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
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Divider(
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.5,
                              ),
                              height: 1,
                            ),
                          ),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: rail ? 0 : 16,
                          ),
                          child: _NavItem(
                            icon: Icons.logout_rounded,
                            label: l10n.logout,
                            showLabel: !rail,
                            selected: false,
                            onTap: () =>
                                Supabase.instance.client.auth.signOut(),
                          ),
                        ),
                        if (!rail)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              'Delwaqty v1.0',
                              style: AppTextStyles.labelMedium.copyWith(
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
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
    final scheme = Theme.of(context).colorScheme;
    final inactive = scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: AppSpacing.borderRadiusLg,
        child: Tooltip(
          message: label,
          waitDuration: const Duration(milliseconds: 400),
          child: InkWell(
            onTap: onTap,
            borderRadius: AppSpacing.borderRadiusLg,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              width: showLabel ? double.infinity : null,
              padding: EdgeInsets.symmetric(
                horizontal: showLabel ? 16 : 0,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                gradient: selected
                    ? const LinearGradient(
                        colors: [AppColors.brandPurple, AppColors.brandViolet],
                      )
                    : null,
                borderRadius: AppSpacing.borderRadiusLg,
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: AppColors.brandPurple.withValues(alpha: 0.32),
                          blurRadius: 14,
                          spreadRadius: -2,
                          offset: const Offset(0, 5),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisAlignment: showLabel
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    color: selected ? Colors.white : inactive,
                    size: 20,
                  ),
                  if (showLabel) ...[
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.labelLarge.copyWith(
                          color: selected ? Colors.white : inactive,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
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
