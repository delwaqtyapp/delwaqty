import 'package:delwaqty/features/platform_features/presentation/pages/platform_switches_page.dart';
import 'package:delwaqty/features/insurance/presentation/pages/admin_insurance_page.dart';
import 'package:flutter/material.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_delivery_pricing_page.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/admin/presentation/pages/platform_intelligence_dashboard.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_regions_management_page.dart';
import 'package:delwaqty/features/admin_management/presentation/pages/admin_management_list_page.dart';
import 'package:delwaqty/features/admin_management/presentation/pages/admin_profile_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_merchants_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_reviews_moderation_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_orders_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_handoff_followups_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_settings_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_settings_menu_page.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/privacy/fingerprint_login_page.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/pages/chat_permissions_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_drivers_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_audit_log_page.dart';
import 'package:delwaqty/features/admin/sanctions/presentation/pages/admin_sanctions_page.dart';
import 'package:delwaqty/features/admin/sanctions/presentation/pages/admin_penalties_policy_page.dart';
import 'package:delwaqty/features/admin/sanctions/presentation/pages/admin_merchant_penalties_page.dart';
import 'package:delwaqty/features/admin/location_tracking/presentation/pages/admin_live_tracking_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_analytics_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/service_performance_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_deliveries_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_push_notifications_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_verifications_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_pharmacy_licenses_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_shop_type_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_work_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_financial_center.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_delivery_intelligence_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_merchant_intelligence_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_provider_intelligence_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_wallet_intelligence_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_transaction_ledger_page.dart';
import 'package:delwaqty/features/_shared/complaints/presentation/pages/admin_complaints_page.dart';
import 'package:delwaqty/features/_shared/suggestions/presentation/pages/admin_suggestions_page.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/pages/admin_support_chat_page.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/pages/support_chat_room_page.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_operations_center.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_detail_page.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_permission_gate.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_commission_management_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_provider_pricing_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_approvals_center_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_quick_actions_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_profile_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_hierarchy_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_pending_deletions_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_topup_requests_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_commission_topups_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_collections_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_settlements_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_grace_management_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_receiving_wallets_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_owner_dashboard_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_payout_requests_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_withdrawal_requests_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_refund_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_categories_management_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_campaigns_page.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_page.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_rules_page.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_drilldown_page.dart';

/// Smooth page transition for the admin module: quick fade + subtle rise.
///
/// F24: [requiredPermission] / [ownerOnly] wrap the page in an
/// [AdminPermissionGate]. Only the sensitive clusters are gated --
/// financial pages on FINANCIAL_VIEW, platform-config on
/// SETTINGS_VIEW, the owner dashboard on the owner -- because the
/// server default matrix already grants every active admin the read
/// codes for orders, members, merchants, drivers, analytics and audit
/// log, so gating those would hide nothing.
Page<void> _adminPage(
  Widget page, {
  bool showFab = true,
  String? keySuffix,
  String? requiredPermission,
  bool ownerOnly = false,
}) {
  final gated = (requiredPermission == null && !ownerOnly)
      ? page
      : AdminPermissionGate(
          requiredPermission: requiredPermission,
          ownerOnly: ownerOnly,
          child: page,
        );
  return CustomTransitionPage<void>(
    key: ValueKey('${page.runtimeType}-$keySuffix'),
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      final slide = Tween<Offset>(
        begin: const Offset(0, 0.03),
        end: Offset.zero,
      ).animate(curved);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(position: slide, child: child),
      );
    },
    child: AdminShell(showFab: showFab, child: gated),
  );
}

class AdminModule extends FeatureModule {
  @override
  String get id => 'admin';

  @override
  String name(BuildContext context) => AppLocalizations.of(context).adminPanel;

  @override
  IconData? get icon => Icons.admin_panel_settings_outlined;

  @override
  bool get isNavModule => false;

  @override
  int get navPriority => 100;

  @override
  Set<ModuleCapability> get capabilities => {
    ModuleCapability.searchable,
    ModuleCapability.hasNotifications,
  };

  @override
  List<RouteBase> get standaloneRoutes => [
    GoRoute(
      path: '/admin',
      pageBuilder: (context, state) =>
          _adminPage(const PlatformIntelligenceDashboard()),
      routes: [
        GoRoute(
          path: 'admins',
          pageBuilder: (context, state) =>
              _adminPage(const AdminManagementListPage()),
          routes: [
            GoRoute(
              path: ':id',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _adminPage(
                  AdminManagementProfilePage(adminId: id),
                  showFab: false,
                  keySuffix: id,
                );
              },
            ),
          ],
        ),
        GoRoute(
          path: 'merchants',
          pageBuilder: (context, state) =>
              _adminPage(const AdminMerchantsPage()),
        ),
        GoRoute(
          path: 'reviews-moderation',
          pageBuilder: (context, state) =>
              _adminPage(const AdminReviewsModerationPage()),
        ),
        GoRoute(
          path: 'orders',
          pageBuilder: (context, state) => _adminPage(const AdminOrdersPage()),
        ),
        // 1395's sweep points the owner at this list; the path is pinned in
        // that migration's postcheck, so it is '/admin/handoffs' here.
        GoRoute(
          path: 'handoffs',
          pageBuilder: (context, state) =>
              _adminPage(const AdminHandoffFollowupsPage()),
        ),
        GoRoute(
          path: 'settings',
          pageBuilder: (context, state) =>
              _adminPage(const AdminSettingsMenuPage()),
          routes: [
            GoRoute(
              path: 'fingerprint-login',
              pageBuilder: (context, state) =>
                  _adminPage(const FingerprintLoginPage(), showFab: false),
            ),
          ],
        ),
        GoRoute(
          path: 'categories',
          pageBuilder: (context, state) =>
              _adminPage(const AdminCategoriesManagementPage()),
        ),
        GoRoute(
          path: 'campaigns',
          pageBuilder: (context, state) =>
              _adminPage(const AdminCampaignsPage()),
        ),
        GoRoute(
          path: 'regions',
          pageBuilder: (context, state) =>
              _adminPage(const AdminRegionsManagementPage()),
        ),
        GoRoute(
          path: 'platform-config',
          pageBuilder: (context, state) => _adminPage(
            const AdminSettingsPage(),
            requiredPermission: 'SETTINGS_VIEW',
          ),
        ),
        GoRoute(
          path: 'chat-permissions',
          pageBuilder: (context, state) =>
              _adminPage(const ChatPermissionsPage()),
        ),
        GoRoute(
          path: 'drivers',
          pageBuilder: (context, state) => _adminPage(const AdminDriversPage()),
        ),
        GoRoute(
          path: 'audit-log',
          pageBuilder: (context, state) =>
              _adminPage(const AdminAuditLogPage(), showFab: false),
        ),

        GoRoute(
          path: 'sanctions',
          pageBuilder: (context, state) =>
              _adminPage(const AdminSanctionsPage()),
        ),
        GoRoute(
          path: 'penalties-policy',
          pageBuilder: (context, state) =>
              _adminPage(const AdminPenaltiesPolicyPage()),
        ),
        GoRoute(
          path: 'merchant-penalties',
          pageBuilder: (context, state) =>
              _adminPage(const AdminMerchantPenaltiesPage()),
        ),
        GoRoute(
          path: 'delivery-pricing',
          pageBuilder: (context, state) =>
              _adminPage(const AdminDeliveryPricingPage()),
        ),
        GoRoute(
          path: 'live-tracking',
          pageBuilder: (context, state) =>
              _adminPage(const AdminLiveTrackingPage()),
        ),
        GoRoute(
          path: 'analytics',
          pageBuilder: (context, state) =>
              _adminPage(const AdminAnalyticsPage()),
        ),
        GoRoute(
          path: 'deliveries',
          pageBuilder: (context, state) =>
              _adminPage(const AdminDeliveriesPage()),
        ),
        GoRoute(
          path: 'push-notifications',
          pageBuilder: (context, state) =>
              _adminPage(const AdminPushNotificationsPage()),
        ),
        GoRoute(
          path: 'verifications',
          pageBuilder: (context, state) =>
              _adminPage(const AdminVerificationsPage()),
        ),
        GoRoute(
          path: 'pharmacy-licenses',
          pageBuilder: (context, state) =>
              _adminPage(const AdminPharmacyLicensesPage()),
        ),
        GoRoute(
          path: 'shop-type-requests',
          pageBuilder: (context, state) => _adminPage(
            const AdminShopTypeRequestsPage(),
            requiredPermission: 'MERCHANT_EDIT',
          ),
        ),
        GoRoute(
          path: 'work-requests',
          pageBuilder: (context, state) => _adminPage(
            AdminWorkRequestsPage(
              focusId: state.uri.queryParameters['id'],
              focusType: state.uri.queryParameters['type'],
              focusTab: state.uri.queryParameters['tab'],
            ),
          ),
        ),
        GoRoute(
          path: 'commissions',
          pageBuilder: (context, state) => _adminPage(
            const AdminCommissionManagementPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'provider-pricing',
          pageBuilder: (context, state) =>
              _adminPage(const AdminProviderPricingPage()),
        ),
        GoRoute(
          path: 'approvals',
          pageBuilder: (context, state) =>
              _adminPage(const AdminApprovalsCenterPage()),
        ),
        GoRoute(
          path: 'complaints',
          pageBuilder: (context, state) =>
              _adminPage(const AdminComplaintsPage()),
        ),
        GoRoute(
          path: 'suggestions',
          pageBuilder: (context, state) =>
              _adminPage(const AdminSuggestionsPage()),
        ),
        GoRoute(
          path: 'support-chat',
          pageBuilder: (context, state) =>
              _adminPage(const AdminSupportChatPage()),
          routes: [
            GoRoute(
              path: 'room/:roomId',
              pageBuilder: (context, state) {
                final roomId = state.pathParameters['roomId']!;
                return _adminPage(
                  SupportChatRoomPage(roomId: roomId),
                  showFab: false,
                  keySuffix: roomId,
                );
              },
            ),
          ],
        ),
        GoRoute(
          path: 'members',
          pageBuilder: (context, state) =>
              _adminPage(const MemberOperationsCenter()),
          routes: [
            GoRoute(
              path: ':id',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _adminPage(
                  MemberDetailPage(memberId: id),
                  showFab: false,
                  keySuffix: id,
                );
              },
            ),
          ],
        ),
        GoRoute(
          path: 'financial-center',
          pageBuilder: (context, state) => _adminPage(
            const AdminFinancialCenter(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'topup-requests',
          pageBuilder: (context, state) => _adminPage(
            const AdminTopupRequestsPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'commission-topups',
          pageBuilder: (context, state) => _adminPage(
            const AdminCommissionTopupsPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'collections',
          pageBuilder: (context, state) => _adminPage(
            const AdminCollectionsPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'settlements',
          pageBuilder: (context, state) => _adminPage(
            const AdminSettlementsPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'grace-management',
          pageBuilder: (context, state) => _adminPage(
            const AdminGraceManagementPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'receiving-wallets',
          pageBuilder: (context, state) => _adminPage(
            const AdminReceivingWalletsPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'radar',
          pageBuilder: (context, state) =>
              _adminPage(const RadarPage(), showFab: false),
          routes: [
            GoRoute(
              path: 'rules',
              pageBuilder: (context, state) =>
                  _adminPage(const RadarRulesPage(), showFab: false),
            ),
            GoRoute(
              path: ':signal',
              pageBuilder: (context, state) => _adminPage(
                RadarDrilldownPage(signal: state.pathParameters['signal']!),
                showFab: false,
                keySuffix: state.pathParameters['signal'],
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'platform-switches',
          pageBuilder: (context, state) =>
              _adminPage(const PlatformSwitchesPage(), ownerOnly: true),
        ),
        GoRoute(
          path: 'insurance',
          pageBuilder: (context, state) => _adminPage(
            const AdminInsurancePage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'owner-dashboard',
          pageBuilder: (context, state) =>
              _adminPage(const AdminOwnerDashboardPage(), ownerOnly: true),
        ),
        GoRoute(
          path: 'delivery-intelligence',
          pageBuilder: (context, state) =>
              _adminPage(const AdminDeliveryIntelligencePage()),
        ),
        GoRoute(
          path: 'merchant-intelligence',
          pageBuilder: (context, state) =>
              _adminPage(const AdminMerchantIntelligencePage()),
        ),
        GoRoute(
          path: 'provider-intelligence',
          pageBuilder: (context, state) =>
              _adminPage(const AdminProviderIntelligencePage()),
        ),
        GoRoute(
          path: 'wallet-intelligence',
          pageBuilder: (context, state) =>
              _adminPage(const AdminWalletIntelligencePage()),
        ),
        GoRoute(
          path: 'transaction-ledger',
          pageBuilder: (context, state) => _adminPage(
            const AdminTransactionLedgerPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'service-performance',
          pageBuilder: (context, state) =>
              _adminPage(const ServicePerformancePage()),
        ),
        GoRoute(
          path: 'actions',
          pageBuilder: (context, state) =>
              _adminPage(const AdminQuickActionsPage()),
        ),
        GoRoute(
          path: 'profile',
          pageBuilder: (context, state) => _adminPage(const AdminProfilePage()),
        ),
        GoRoute(
          path: 'hierarchy',
          pageBuilder: (context, state) =>
              _adminPage(const AdminHierarchyPage()),
        ),
        GoRoute(
          path: 'payout-requests',
          // 1022: the four payout RPCs are owner only, so the queue is too.
          // The permission alone is no longer enough to open it: an admin who
          // still holds FINANCIAL_SETTLEMENT_APPROVE would otherwise reach a
          // page whose every row is a FORBIDDEN.
          pageBuilder: (context, state) =>
              _adminPage(const AdminPayoutRequestsPage(), ownerOnly: true),
        ),
        GoRoute(
          path: 'withdrawal-requests',
          // 1022: the captain withdrawal queue needs the same permission its
          // RPCs require (605, 601). Without the gate the page opened for an
          // admin who holds no financial permission and showed only the
          // server's FORBIDDEN.
          pageBuilder: (context, state) => _adminPage(
            const AdminWithdrawalRequestsPage(),
            requiredPermission: 'FINANCIAL_SETTLEMENT_APPROVE',
          ),
        ),
        GoRoute(
          path: 'refund-requests',
          pageBuilder: (context, state) => _adminPage(
            const AdminRefundRequestsPage(),
            requiredPermission: 'FINANCIAL_VIEW',
          ),
        ),
        GoRoute(
          path: 'pending-deletions',
          pageBuilder: (context, state) =>
              _adminPage(const AdminPendingDeletionsPage()),
        ),
      ],
    ),
  ];
}
