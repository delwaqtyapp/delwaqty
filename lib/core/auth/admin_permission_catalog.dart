/// The admin permission vocabulary, as the SERVER defines it.
///
/// Source of truth: `_valid_permission` (supabase/migrations/477_verified_badge.sql)
/// and `_owner_only_permission` (554). The UI may only ever send a code from
/// this list. test/core/auth/admin_permission_catalog_test.dart pins the list
/// against those SQL files so the two cannot drift apart again (the old
/// member-drawer chips sent codes the server rejects as "Unknown permission").
///
/// Everything here is UI state. The server enforces who may grant what.
library;

/// Groups shown in the permission picker, in display order.
enum AdminPermissionGroup {
  members,
  orders,
  merchants,
  drivers,
  offers,
  finance,
  support,
  admins,
  platform,
}

const Map<AdminPermissionGroup, List<String>> kAdminPermissionGroups = {
  AdminPermissionGroup.members: [
    'MEMBER_VIEW',
    'MEMBER_VIEW_TIMELINE',
    'MEMBER_VIEW_COMPLAINTS',
    'MEMBER_VIEW_DOCUMENTS',
    'MEMBER_VIEW_LOCATION',
    'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_WARN',
    'MEMBER_RESTRICT',
    'MEMBER_SUSPEND',
    'MEMBER_MODERATE',
    'MEMBER_BAN',
    'MEMBER_DELETE',
  ],
  AdminPermissionGroup.orders: [
    'ORDER_VIEW',
    'ORDER_MANAGE',
    'ORDER_DISPATCH',
    'ORDER_CANCEL',
  ],
  AdminPermissionGroup.merchants: [
    'MERCHANT_VIEW',
    'MERCHANT_EDIT',
    'MERCHANT_APPROVE',
    'MERCHANT_SUSPEND',
    // 1355: pharmacy license approval (server _valid_permission, 1355).
    'PHARMACY_LICENSE_APPROVE',
    // 1387: shop-types registry management (server _valid_permission, 1387).
    'SHOP_TYPES_MANAGE',
  ],
  AdminPermissionGroup.drivers: [
    'DRIVER_VIEW',
    'DRIVER_APPROVE',
    'DRIVER_VERIFY',
    'DRIVER_SUSPEND',
  ],
  AdminPermissionGroup.offers: [
    'OFFER_CREATE',
    'OFFER_REVIEW',
    'OFFER_APPROVE',
    'OFFER_PUBLISH',
  ],
  AdminPermissionGroup.finance: [
    'FINANCIAL_VIEW',
    'FINANCIAL_SETTLEMENT_APPROVE',
    'FINANCIAL_TOPUP_APPROVE',
    'FINANCIAL_WALLET_MANAGE',
    'FINANCIAL_COLLECT',
    'PLATFORM_REVENUE',
  ],
  AdminPermissionGroup.support: [
    'ESCALATION_VIEW',
    'ESCALATION_RESOLVE',
    'EMERGENCY_VIEW',
    'EMERGENCY_AUDIO',
  ],
  AdminPermissionGroup.admins: [
    'ADMIN_CREATE',
    'ADMIN_ASSIGN',
    'ADMIN_ROLE_ASSIGN',
    'ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN',
    'ADMIN_SUSPEND',
  ],
  AdminPermissionGroup.platform: [
    'ANALYTICS_VIEW',
    'AUDIT_LOG_VIEW',
    'SETTINGS_VIEW',
    'SETTINGS_EDIT',
    'VERIFICATION_GRANT',
  ],
};

/// Every code the client may send, in display order.
final List<String> kAdminPermissionCodes = [
  for (final codes in kAdminPermissionGroups.values) ...codes,
];

/// Catalogue codes that gate nothing on the server, with the reason. The
/// grant UI must not offer these: an admin can grant one, the grant saves,
/// and nothing in the system changes. The codes stay in the catalogue because
/// `_valid_permission` still accepts them (removing a code is a server
/// decision, not a UI one); they are hidden from the offering surfaces.
///
/// When a migration gives one of these a real guard, delete its entry here.
const Map<String, String> kAdminPermissionGatesNothing = {
  // 651 lists ADMIN_ASSIGN for appointing, but no guard reads it: every
  // occurrence is inside a list, never in a check. 885 gates appointing on the
  // action's own code (ADMIN_REGION_ASSIGN, ADMIN_ROLE_ASSIGN) instead.
  'ADMIN_ASSIGN': 'listed for appointing, but no guard reads it; 885 gates appointing on the action\'s own code',
  // 885's first draft gated the creation wrappers on ADMIN_CREATE; creation
  // stays owner-only (a granted admin minting admins is privilege escalation),
  // so no guard reads the code.
  'ADMIN_CREATE': 'creation stays owner-only (885); no guard reads this code',
  // 1433: the rest of the family. The one site that ever read ADMIN_ROLE_ASSIGN
  // was admin_apply_role_template, now _legacy_ and revoked from authenticated
  // by 534; every delegation RPC is owner-only there. 1433 drops them from the
  // default set and refuses them in grant_admin_permission.
  'ADMIN_ROLE_ASSIGN': 'the only reader was admin_apply_role_template, legacy and revoked by 534',
  'ADMIN_REGION_ASSIGN':
      'region assignment is owner-only since 534; no guard reads this code',
  'ADMIN_SUPERVISOR_ASSIGN':
      'supervisor changes are owner-only since 534; no guard reads this code',
  'ADMIN_SUSPEND': 'deactivate and reactivate are owner-only since 534; no guard reads this code',
};

/// True when [code] is in the catalogue but gates nothing on the server.
/// Granting it is a no-op the admin cannot see; never offer it.
bool adminPermissionGatesNothing(String code) =>
    kAdminPermissionGatesNothing.containsKey(code);

/// Client copy of the server's `_owner_only_permission` (554, allowlisted in
/// 603 via `_delegable_permission`): only the owner may grant or revoke
/// these. Used to disable the chips for delegates; the server decides.
/// When unsure, a code is owner-only.
bool isOwnerOnlyPermission(String code) =>
    code.startsWith('FINANCIAL_') ||
    code.startsWith('ADMIN_') ||
    const {
      'PLATFORM_REVENUE',
      'VERIFICATION_GRANT',
      'MEMBER_BAN',
      'MEMBER_DELETE',
      'SETTINGS_EDIT',
      'OFFER_APPROVE',
      'OFFER_PUBLISH',
      'ORDER_CANCEL',
      'EMERGENCY_AUDIO',
      'MEMBER_MODERATE',
      'MEMBER_VIEW_DOCUMENTS',
      'MEMBER_VIEW_LOCATION',
      'MEMBER_VIEW_CHAT_HISTORY',
      'AUDIT_LOG_VIEW',
      'PHARMACY_LICENSE_APPROVE',
      'SHOP_TYPES_MANAGE',
    }.contains(code);

/// What [granted] a given actor can offer to revoke: the owner anything, a
/// delegate nothing that is owner-only (the server refuses those). Whether a
/// row is inside the delegate's area is only known to the server, which says
/// so in plain words.
List<String> revocablePermissions(
  Iterable<String> granted, {
  required bool isOwner,
}) =>
    granted.where((p) => isOwner || !isOwnerOnlyPermission(p)).toSet().toList();

/// L1: groups [effective] permission codes by catalog group for the
/// profile page, filtered by [query] against the code or its [labelOf]
/// label. Codes outside the catalog (future codes the client does not
/// know yet) come back in [ungrouped] instead of being dropped.
({Map<AdminPermissionGroup, List<String>> grouped, List<String> ungrouped})
groupEffectivePermissions(
  List<String> effective,
  String query, {
  required String Function(String code) labelOf,
}) {
  final q = query.trim().toLowerCase();
  bool matches(String code) =>
      q.isEmpty ||
      labelOf(code).toLowerCase().contains(q) ||
      code.toLowerCase().contains(q);
  final shown = effective.where(matches).toList();
  final grouped = <AdminPermissionGroup, List<String>>{};
  for (final entry in kAdminPermissionGroups.entries) {
    final codes = entry.value.where(shown.contains).toList();
    if (codes.isNotEmpty) grouped[entry.key] = codes;
  }
  final ungrouped = shown
      .where((c) => !kAdminPermissionCodes.contains(c))
      .toList();
  return (grouped: grouped, ungrouped: ungrouped);
}
