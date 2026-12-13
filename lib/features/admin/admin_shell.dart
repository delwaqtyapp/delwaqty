import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/shared/widgets/responsive_content.dart';
import 'package:delwaqty/core/localization/admin_locale_provider.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_icons.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart'
    show adminIsOwnerProvider;
import 'package:delwaqty/features/admin/floating_sidebar/sidebar_theme.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart'
    show myAdminPermissionsProvider;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/floating_glass_buttons.dart';
import 'package:delwaqty/shared/widgets/glass_side_menu.dart';

class _AdminNavItem {
  const _AdminNavItem({
    required this.path,
    required this.icon,
    required this.label,
    this.permission,
  });

  final String path;
  final IconData icon;
  final String Function(AppLocalizations) label;

  /// F24: the permission code the viewer must hold to see this entry.
  /// Null means open to every admin. The owner always passes (the
  /// RPC's owner set doesn't list FINANCIAL_VIEW, so the owner check
  /// is OR-ed in by the caller).
  final String? permission;
}

/// F24: whether a nav item is shown for the current viewer. While the
/// permissions are still loading (or the read failed) the item stays
/// visible: the drawer is navigation only and the route guard
/// (AdminPermissionGate) is the enforcement.
bool _navItemVisible(
  _AdminNavItem item,
  bool permissionsLoaded,
  bool isOwner,
  Set<String> codes,
) {
  final p = item.permission;
  if (p == null) return true;
  if (!permissionsLoaded) return true;
  return isOwner || codes.contains(p);
}

class _AdminNavGroup {
  const _AdminNavGroup({required this.label, required this.items});

  final String Function(AppLocalizations) label;
  final List<_AdminNavItem> items;
}

final List<_AdminNavGroup> _adminGroups = [
  _AdminNavGroup(
    label: (l) => l.adminLeadershipSection,
    items: [
      _AdminNavItem(
        path: '/admin',
        icon: Icons.speed_rounded,
        label: (l) => l.adminCommandCenter,
      ),
      _AdminNavItem(
        path: '/admin/analytics',
        icon: Icons.insights_rounded,
        label: (l) => l.adminAnalytics,
      ),
      _AdminNavItem(
        path: '/admin/service-performance',
        icon: Icons.leaderboard_rounded,
        label: (l) => l.adminServicePerformance,
      ),
      _AdminNavItem(
        path: '/admin/delivery-intelligence',
        icon: Icons.route_rounded,
        label: (l) => l.adminDeliveryIntelligence,
      ),
      _AdminNavItem(
        path: '/admin/merchant-intelligence',
        icon: Icons.shopping_bag_rounded,
        label: (l) => l.adminMerchantIntelligence,
      ),
    ],
  ),
  _AdminNavGroup(
    label: (l) => l.adminMembersSection,
    items: [
      _AdminNavItem(
        path: '/admin/members',
        icon: Icons.people_rounded,
        label: (l) => l.adminMembers,
      ),
      _AdminNavItem(
        path: '/admin/verifications',
        icon: Icons.verified_user_rounded,
        label: (l) => l.adminVerifications,
      ),
      _AdminNavItem(
        path: '/admin/pharmacy-licenses',
        icon: Icons.local_pharmacy_rounded,
        label: (l) => l.pharmacyLicenseAdminTitle,
      ),
      _AdminNavItem(
        path: '/admin/work-requests',
        icon: Icons.work_outline_rounded,
        label: (l) => l.adminWorkRequests,
      ),
      _AdminNavItem(
        path: '/admin/approvals',
        icon: Icons.fact_check_rounded,
        label: (l) => l.adminApprovals,
      ),
      _AdminNavItem(
        path: '/admin/sanctions',
        icon: Icons.gavel_rounded,
        label: (l) => l.sanctions,
      ),
      _AdminNavItem(
        path: '/admin/complaints',
        icon: Icons.warning_amber_rounded,
        label: (l) => l.complaints,
      ),
      _AdminNavItem(
        path: '/admin/suggestions',
        icon: Icons.lightbulb_outline_rounded,
        label: (l) => l.suggestions,
      ),
    ],
  ),
  _AdminNavGroup(
    label: (l) => l.adminOperationsSection,
    items: [
      _AdminNavItem(
        path: '/admin/orders',
        icon: Icons.receipt_long_rounded,
        label: (l) => l.adminOrdersPage,
      ),
      _AdminNavItem(
        path: '/admin/deliveries',
        icon: Icons.delivery_dining_rounded,
        label: (l) => l.adminDeliveries,
      ),
      _AdminNavItem(
        path: '/admin/drivers',
        icon: Icons.local_shipping_rounded,
        label: (l) => l.adminDrivers,
      ),
      _AdminNavItem(
        path: '/admin/live-tracking',
        icon: Icons.map_rounded,
        label: (l) => l.liveTracking,
      ),
      _AdminNavItem(
        path: '/admin/support-chat',
        icon: Icons.chat_bubble_rounded,
        label: (l) => l.supportChat,
      ),
    ],
  ),
  _AdminNavGroup(
    label: (l) => l.adminFinancialSection,
    items: [
      _AdminNavItem(
        path: '/admin/financial-center',
        icon: Icons.account_balance_rounded,
        permission: 'FINANCIAL_VIEW',
        label: (l) => l.adminFinancialCenter,
      ),
      _AdminNavItem(
        path: '/admin/topup-requests',
        icon: Icons.swap_horiz_rounded,
        permission: 'FINANCIAL_VIEW',
        label: (l) => l.pendingTopups,
      ),
      _AdminNavItem(
        path: '/admin/settlements',
        icon: Icons.payments_rounded,
        permission: 'FINANCIAL_VIEW',
        label: (l) => l.settlements,
      ),
      _AdminNavItem(
        path: '/admin/collections',
        icon: Icons.receipt_long_rounded,
        permission: 'FINANCIAL_VIEW',
        label: (l) => l.regionalCollections,
      ),
      _AdminNavItem(
        path: '/admin/commissions',
        icon: Icons.percent_rounded,
        permission: 'FINANCIAL_VIEW',
        label: (l) => l.adminCommissions,
      ),
      _AdminNavItem(
        path: '/admin/transaction-ledger',
        icon: Icons.menu_book_rounded,
        permission: 'FINANCIAL_VIEW',
        label: (l) => l.adminTransactionLedger,
      ),
    ],
  ),
  _AdminNavGroup(
    label: (l) => l.adminPlatformSection,
    items: [
      _AdminNavItem(
        path: '/admin/regions',
        icon: Icons.public_rounded,
        label: (l) => l.manageRegions,
      ),
      _AdminNavItem(
        path: '/admin/categories',
        icon: Icons.category_rounded,
        label: (l) => l.adminCategories,
      ),
      _AdminNavItem(
        path: '/admin/campaigns',
        icon: Icons.view_carousel_rounded,
        label: (l) => l.adminBannersTitle,
      ),
      _AdminNavItem(
        path: '/admin/merchants',
        icon: Icons.storefront_rounded,
        label: (l) => l.adminMerchants,
      ),
      _AdminNavItem(
        path: '/admin/push-notifications',
        icon: Icons.campaign_rounded,
        label: (l) => l.adminPushNotifications,
      ),
      _AdminNavItem(
        path: '/admin/audit-log',
        icon: Icons.history_rounded,
        label: (l) => l.auditLog,
      ),
      _AdminNavItem(
        path: '/admin/settings',
        icon: Icons.tune_rounded,
        permission: 'SETTINGS_VIEW',
        label: (l) => l.adminSettingsMenu,
      ),
    ],
  ),
];

const _bottomNavPaths = [
  '/admin',
  '/admin/orders',
  '/admin/financial-center',
  '/admin/members',
  '/admin/actions',
];

class AdminShellScope extends InheritedWidget {
  const AdminShellScope({
    super.key,
    required this.openDrawer,
    required super.child,
  });

  final VoidCallback openDrawer;

  static AdminShellScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdminShellScope>();

  @override
  bool updateShouldNotify(covariant InheritedWidget oldWidget) => false;
}

/// Converts [_adminGroups] into [DrawerEntry] items for [GlassSideMenuController].
/// F24: permission-gated entries are hidden for viewers who may not
/// open them (the caller passes the already-read permission state).
List<DrawerEntry> buildAdminDrawerEntries(
  BuildContext context, {
  bool permissionsLoaded = false,
  bool isOwner = false,
  Set<String> codes = const {},
}) {
  return [
    for (final group in _adminGroups)
      for (final item in group.items)
        if (_navItemVisible(item, permissionsLoaded, isOwner, codes))
          DrawerEntry(
            id: 'admin-${item.path}',
            label: (ctx) => item.label(AppLocalizations.of(ctx)),
            icon: item.icon,
            position:
                item.path == '/admin/settings' ||
                    item.path == '/admin/platform-config' ||
                    item.path == '/admin/profile'
                ? DrawerPosition.settings
                : DrawerPosition.body,
            onTap: (ctx, _) => ctx.go(item.path),
          ),
  ];
}

/// Global burger / menu button that opens the floating glass admin menu.
class AdminMenuButton extends ConsumerStatefulWidget {
  const AdminMenuButton({super.key, this.color});

  final Color? color;

  @override
  ConsumerState<AdminMenuButton> createState() => _AdminMenuButtonState();
}

class _AdminMenuButtonState extends ConsumerState<AdminMenuButton> {
  final GlobalKey _key = GlobalKey();

  void _openMenu() {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    final anchor = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final ownerAsync = ref.read(adminIsOwnerProvider);
    final permsAsync = ref.read(myAdminPermissionsProvider);
    GlassSideMenuController.open(
      context,
      ref,
      anchor: anchor,
      drawerEntries: buildAdminDrawerEntries(
        context,
        permissionsLoaded: permsAsync.hasValue,
        isOwner: ownerAsync.value ?? false,
        codes: permsAsync.value ?? const <String>{},
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: FloatingGlassCircleButton(
        key: _key,
        size: 40,
        tooltip: l10n.openMenuTooltip,
        onTap: _openMenu,
        child: Icon(AppIcons.navDrawer, color: widget.color, size: 20),
      ),
    );
  }
}

/// Floating glass panel shared by the wide sidebar and the narrow drawer:
/// detached from the screen edge (the parent adds the margin), rounded 24,
/// frosted over the canvas gradient, brand-purple active states inside.
/// The [SidebarTheme] gradient is kept but translucent so the canvas glow
/// shows through the blur.
class _FloatingSidebarPanel extends StatelessWidget {
  const _FloatingSidebarPanel({required this.sth, required this.child});

  final SidebarTheme sth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: AppSpacing.borderRadiusCard,
        boxShadow: [
          BoxShadow(
            color: sth.cardShadowColor,
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: AppSpacing.borderRadiusCard,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [
                  sth.cardGradientTop.withValues(alpha: 0.88),
                  sth.cardGradientBottom.withValues(alpha: 0.88),
                ],
              ),
              border: Border.all(color: sth.cardBorderColor),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key, required this.child, this.showFab = true});

  final Widget child;
  final bool showFab;

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  void _navigateTo(BuildContext context, String path) {
    // W-005: the sidebar/drawer is the only admin surface that navigated
    // with `go`. Every other admin navigation (Members tiles, Quick Actions,
    // Command Center) uses `push`, and `go` from the sidebar left the app
    // on #/admin for /admin/approvals while the identical destination works
    // via `push`. Align the shell on `push`.
    // Close an open drawer FIRST: pushing while it is open would stack the
    // new page on top of the drawer route, and popping afterwards would pop
    // the new page instead of the drawer.
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
    // Tapping the already-active entry must not stack a duplicate page.
    if (GoRouterState.of(context).matchedLocation == path) return;
    context.push(path);
  }

  int _currentBottomIndex(BuildContext context) {
    final path = GoRouterState.of(context).matchedLocation;
    for (var i = 0; i < _bottomNavPaths.length; i++) {
      if (path == _bottomNavPaths[i] ||
          (_bottomNavPaths[i] != '/admin' &&
              path.startsWith(_bottomNavPaths[i]))) {
        return i;
      }
    }
    return -1;
  }

  void _onBottomNavTap(int index) {
    if (index < _bottomNavPaths.length) {
      context.go(_bottomNavPaths[index]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final adminLocale = ref.watch(adminLocaleProvider);
    final isRtl = adminLocale.languageCode == 'ar';

    return Localizations.override(
      context: context,
      locale: adminLocale,
      delegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      child: Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AdminShellScope(
          openDrawer: () => _scaffoldKey.currentState?.openDrawer(),
          child: Builder(
            builder: (context) {
              final showBottomBar =
                  widget.showFab && MediaQuery.sizeOf(context).width < 1100;
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (didPop) return;
                  _handleBack(context);
                },
                child: Scaffold(
                  key: _scaffoldKey,
                  drawer: _AdminDrawer(
                    isRtl: isRtl,
                    onNavigate: (path) => _navigateTo(context, path),
                  ),
                  bottomNavigationBar: showBottomBar
                      ? _AdminBottomNavBar(
                          currentIndex: _currentBottomIndex(context),
                          onTap: _onBottomNavTap,
                          isRtl: isRtl,
                        )
                      : null,
                  body: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 1100;
                      final content = _AdminCanvas(child: widget.child);
                      if (!wide) {
                        return content;
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(AppSpacing.d12),
                            child: _AdminSidebar(
                              isRtl: isRtl,
                              onNavigate: (path) => _navigateTo(context, path),
                            ),
                          ),
                          Expanded(child: content),
                        ],
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// System back on any admin page: pop a pushed page, otherwise go to the
  /// dashboard, and only on the dashboard ask before leaving the app.
  /// Open drawers, sheets, dialogs and the notifications panel handle back
  /// themselves before this runs.
  void _handleBack(BuildContext context) {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
      return;
    }
    final router = GoRouter.of(context);
    switch (adminBackAction(
      canPop: router.canPop(),
      path: GoRouterState.of(context).matchedLocation,
    )) {
      case AdminBackAction.pop:
        router.pop();
      case AdminBackAction.goDashboard:
        router.go('/admin');
      case AdminBackAction.confirmExit:
        final l10n = AppLocalizations.of(context);
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            // Brand mark, same asset as the customer app's exit dialog.
            icon: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
              child: Image(
                image: const AssetImage('assets/branding/logo_icon.webp'),
                width: 52,
                height: 52,
                fit: BoxFit.contain,
              ),
            ),
            title: Text(l10n.exitAppTitle, textAlign: TextAlign.center),
            content: Text(l10n.exitAppConfirm, textAlign: TextAlign.center),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(l10n.cancel),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  SystemNavigator.pop();
                },
                child: Text(l10n.exitApp),
              ),
            ],
          ),
        );
    }
  }
}

enum AdminBackAction { pop, goDashboard, confirmExit }

/// Decides what system back does on an admin page. Pure, so it is tested.
@visibleForTesting
AdminBackAction adminBackAction({required bool canPop, required String path}) {
  if (canPop) return AdminBackAction.pop;
  if (path != '/admin') return AdminBackAction.goDashboard;
  return AdminBackAction.confirmExit;
}

/// Soft layered canvas behind every admin page — a gentle brand-tinted glow
/// that adapts to the active brightness via the registered [SidebarTheme],
/// topped with a slim brand gradient rule so the workspace reads as branded.
class _AdminCanvas extends StatelessWidget {
  const _AdminCanvas({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topCenter,
          end: AlignmentDirectional.bottomCenter,
          colors: isDark
              ? [
                  AppColors.surfaceContainerHighDark,
                  scheme.surface,
                  AppColors.surfaceContainerLowDark,
                ]
              : [
                  AppColors.brandLavenderSoft,
                  AppColors.brandSoftGray,
                  scheme.surface,
                ],
          stops: const [0, 0.42, 1],
        ),
      ),
      child: Column(
        children: [
          const SizedBox(
            height: 4,
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.brandPurple,
                    AppColors.brandViolet,
                    AppColors.brandCyan,
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: Builder(
              builder: (context) {
                // Admin pages already pad themselves (12 to 16 px). Stacking a
                // shell gutter on top left two empty bars on a phone, so
                // phones get no extra gutter; wider screens keep a small one.
                final width = MediaQuery.sizeOf(context).width;
                final horizontal = width < 600
                    ? 0.0
                    : (width < 900 ? 8.0 : 24.0);
                return ResponsiveContent(
                  maxWidth: 1240,
                  padding: EdgeInsets.symmetric(horizontal: horizontal),
                  child: child,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminBottomNavBar extends StatelessWidget {
  const _AdminBottomNavBar({
    required this.currentIndex,
    required this.onTap,
    required this.isRtl,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final bool isRtl;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    final items = [
      _BottomNavEntry(Icons.home_rounded, l10n.home),
      _BottomNavEntry(Icons.receipt_long_rounded, l10n.orders),
      _BottomNavEntry(
        Icons.account_balance_wallet_rounded,
        l10n.adminNavFinance,
      ),
      _BottomNavEntry(Icons.people_rounded, l10n.adminNavMembers),
      _BottomNavEntry(Icons.apps_rounded, l10n.adminNavMore),
    ];

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        decoration: BoxDecoration(
          color: isDark ? scheme.surfaceContainerHigh : Colors.white,
          borderRadius: AppSpacing.borderRadiusXxl,
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
          boxShadow: [
            BoxShadow(
              color: isDark
                  ? AppColors.shadowFloat.withValues(alpha: 0.45)
                  : AppColors.shadowBrand.withValues(alpha: 0.3),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: List.generate(items.length, (i) {
              return Expanded(
                child: _BottomNavTile(
                  entry: items[i],
                  isActive: currentIndex == i,
                  onTap: () => onTap(i),
                  isDark: isDark,
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _BottomNavTile extends StatelessWidget {
  const _BottomNavTile({
    required this.entry,
    required this.isActive,
    required this.onTap,
    required this.isDark,
  });

  final _BottomNavEntry entry;
  final bool isActive;
  final VoidCallback onTap;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: entry.label,
      button: true,
      selected: isActive,
      child: Tooltip(
        message: entry.label,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Builder(
            builder: (context) {
              final inactive = isDark
                  ? Colors.white.withValues(alpha: 0.55)
                  : Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: 0.5);
              final color = isActive ? AppColors.brandPurple : inactive;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 3,
                    width: isActive ? 26 : 0,
                    decoration: BoxDecoration(
                      color: AppColors.brandPurple,
                      borderRadius: AppSpacing.borderRadiusSm,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Icon(entry.icon, size: 24, color: color),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      entry.label,
                      maxLines: 1,
                      style: AppTextStyles.labelSmall.copyWith(
                        color: color,
                        fontWeight: isActive
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BottomNavEntry {
  const _BottomNavEntry(this.icon, this.label);
  final IconData icon;
  final String label;
}

class _AdminSidebar extends ConsumerWidget {
  const _AdminSidebar({required this.isRtl, required this.onNavigate});

  final bool isRtl;
  final void Function(String path) onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final sth =
        Theme.of(context).extension<SidebarTheme>() ?? SidebarTheme.light;
    final path = GoRouterState.of(context).matchedLocation;
    // F24: hide permission-gated entries (empty groups hide too).
    final permsAsync = ref.watch(myAdminPermissionsProvider);
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final codes = permsAsync.value ?? const <String>{};
    final loaded = permsAsync.hasValue;
    bool visible(_AdminNavItem item) =>
        _navItemVisible(item, loaded, isOwner, codes);

    return SizedBox(
      width: 256,
      child: _FloatingSidebarPanel(
        sth: sth,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
              child: _AdminMasthead(sth: sth, l10n: l10n),
            ),
            Expanded(
              child: ListView(
                key: const Key('adminSidebarScroll'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                children: [
                  for (final group in _adminGroups)
                    if (group.items.any(visible)) ...[
                      _AdminSectionLabel(label: group.label(l10n), sth: sth),
                      for (final item in group.items)
                        if (visible(item))
                          _PremiumNavTile(
                            item: item,
                            isActive: path == item.path,
                            sth: sth,
                            onTap: () => onNavigate(item.path),
                          ),
                    ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
              child: _AdminSidebarFooter(sth: sth, l10n: l10n),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminMasthead extends StatelessWidget {
  const _AdminMasthead({required this.sth, required this.l10n});

  final SidebarTheme sth;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            AppColors.brandPurple,
            AppColors.brandViolet,
            AppColors.brandCyan,
          ],
        ),
        borderRadius: AppSpacing.borderRadiusXl,
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowFloat.withValues(alpha: 0.5),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: AppSpacing.borderRadiusLg,
              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
            ),
            child: const Icon(
              Icons.admin_panel_settings_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.adminPanel,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.adminCommandCenter,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminSectionLabel extends StatelessWidget {
  const _AdminSectionLabel({required this.label, required this.sth});

  final String label;
  final SidebarTheme sth;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 16, 10, 6),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 4,
            decoration: BoxDecoration(
              color: sth.sectionTitleColor.withValues(alpha: 0.9),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              label,
              style: AppTextStyles.labelSmall.copyWith(
                color: sth.sectionTitleColor,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _PremiumNavTile extends StatefulWidget {
  const _PremiumNavTile({
    required this.item,
    required this.isActive,
    required this.sth,
    required this.onTap,
  });

  final _AdminNavItem item;
  final bool isActive;
  final SidebarTheme sth;
  final VoidCallback onTap;

  @override
  State<_PremiumNavTile> createState() => _PremiumNavTileState();
}

class _PremiumNavTileState extends State<_PremiumNavTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final item = widget.item;
    final isActive = widget.isActive;
    final sth = widget.sth;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10.5),
          decoration: BoxDecoration(
            borderRadius: AppSpacing.borderRadiusLg,
            gradient: isActive
                ? LinearGradient(
                    colors: [
                      sth.selectedGradientStart,
                      sth.selectedGradientEnd,
                    ],
                  )
                : (_hovered
                      ? LinearGradient(
                          colors: [
                            sth.selectedGradientStart.withValues(alpha: 0.08),
                            sth.selectedGradientEnd.withValues(alpha: 0.04),
                          ],
                        )
                      : null),
            boxShadow: isActive
                ? [
                    BoxShadow(
                      color: sth.selectedIndicatorColor.withValues(alpha: 0.32),
                      blurRadius: 14,
                      spreadRadius: -2,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Icon(
                item.icon,
                size: 19,
                color: isActive
                    ? Colors.white
                    : _hovered
                    ? sth.selectedGradientStart
                    : sth.iconColor,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.label(l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.labelLarge.copyWith(
                    fontWeight: isActive || _hovered
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: isActive
                        ? Colors.white
                        : _hovered
                        ? sth.textPrimary
                        : sth.textPrimary.withValues(alpha: 0.92),
                  ),
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: isActive ? 6 : 0,
                height: isActive ? 6 : 0,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminSidebarFooter extends StatelessWidget {
  const _AdminSidebarFooter({required this.sth, required this.l10n});

  final SidebarTheme sth;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: sth.quickSettingsBackground,
        borderRadius: AppSpacing.borderRadiusXl,
        border: Border.all(color: sth.dividerColor),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.brandPurple, AppColors.brandViolet],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              ),
              borderRadius: AppSpacing.borderRadiusLg,
            ),
            child: const Icon(
              Icons.shield_rounded,
              color: Colors.white,
              size: 19,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.adminPanel,
                  style: AppTextStyles.labelMedium.copyWith(
                    color: sth.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  l10n.adminManagementMode,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: sth.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminDrawer extends ConsumerStatefulWidget {
  const _AdminDrawer({required this.isRtl, required this.onNavigate});

  final bool isRtl;
  final void Function(String path) onNavigate;

  @override
  ConsumerState<_AdminDrawer> createState() => _AdminDrawerState();
}

class _AdminDrawerState extends ConsumerState<_AdminDrawer> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final sth =
        Theme.of(context).extension<SidebarTheme>() ?? SidebarTheme.light;
    final currentPath = GoRouterState.of(context).matchedLocation;
    final trimmed = _query.trim().toLowerCase();
    // F24: hide permission-gated entries (empty groups hide too).
    final permsAsync = ref.watch(myAdminPermissionsProvider);
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final codes = permsAsync.value ?? const <String>{};
    final loaded = permsAsync.hasValue;
    bool visible(_AdminNavItem item) =>
        _navItemVisible(item, loaded, isOwner, codes);

    final List<Widget> navTiles = [];
    if (trimmed.isEmpty) {
      for (final group in _adminGroups) {
        final items = group.items.where(visible).toList();
        if (items.isEmpty) continue;
        navTiles.add(_AdminSectionLabel(label: group.label(l10n), sth: sth));
        for (final item in items) {
          navTiles.add(
            _PremiumNavTile(
              item: item,
              isActive: currentPath == item.path,
              sth: sth,
              onTap: () => widget.onNavigate(item.path),
            ),
          );
        }
      }
    } else {
      var foundCount = 0;
      for (final group in _adminGroups) {
        final matches = group.items
            .where(
              (i) =>
                  visible(i) && i.label(l10n).toLowerCase().contains(trimmed),
            )
            .toList();
        if (matches.isNotEmpty) {
          navTiles.add(_AdminSectionLabel(label: group.label(l10n), sth: sth));
          for (final item in matches) {
            foundCount++;
            navTiles.add(
              _PremiumNavTile(
                item: item,
                isActive: currentPath == item.path,
                sth: sth,
                onTap: () => widget.onNavigate(item.path),
              ),
            );
          }
        }
      }
      if (foundCount == 0) {
        navTiles.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            child: Center(
              child: Text(
                l10n.noResults,
                style: AppTextStyles.labelLarge.copyWith(
                  color: sth.textSecondary,
                ),
              ),
            ),
          ),
        );
      }
    }

    // The drawer stays a real Drawer (ScaffoldState.openDrawer /
    // isDrawerOpen / closeDrawer all keep working), but its surface is the
    // same floating glass panel as the wide sidebar: transparent Drawer,
    // detached by a margin, rounded 24.
    return SafeArea(
      child: Drawer(
        width: 300,
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 0, 12),
          child: _FloatingSidebarPanel(
            sth: sth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                  child: _AdminMasthead(sth: sth, l10n: l10n),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _query = v),
                    // P3 lesson: a bare AppTextStyles token has no
                    // fontFamily, and TextField.style / hintStyle REPLACE
                    // the ambient style, so Arabic text here would render
                    // as tofu. Base both on the theme entry, which carries
                    // the resolved (Cairo) family.
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: sth.textPrimary),
                    decoration: InputDecoration(
                      hintText: l10n.search,
                      hintStyle: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(
                            color: sth.textSecondary.withValues(alpha: 0.7),
                          ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: sth.iconColor,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              tooltip: l10n.clear,
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: sth.quickSettingsBackground,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: AppSpacing.borderRadiusLg,
                        borderSide: BorderSide(color: sth.dividerColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: AppSpacing.borderRadiusLg,
                        borderSide: BorderSide(color: sth.dividerColor),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1, color: Colors.transparent),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    children: navTiles,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
                  child: _AdminSidebarFooter(sth: sth, l10n: l10n),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
