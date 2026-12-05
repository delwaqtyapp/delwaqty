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
  services,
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
  ],
  AdminPermissionGroup.drivers: [
    'DRIVER_VIEW',
    'DRIVER_APPROVE',
    'DRIVER_VERIFY',
    'DRIVER_SUSPEND',
  ],
  AdminPermissionGroup.services: [
    'SERVICE_MANAGE',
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
    'SETTLE',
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
      // 766: real capabilities with no code until now, and not on the 603
      // delegable allowlist, so they are owner-only until the owner says
      // otherwise (fail-closed, the same rule as every other code).
      'SERVICE_MANAGE',
      'SETTLE',
    }.contains(code);

/// Client copy of the server's `_finance_admin_code` (744, DT-07): the five
/// finance codes. They are not delegable, so [isOwnerOnlyPermission] answers
/// true for them - but a delegate may still HOLD one when the owner grants
/// them an appointment right (744 G4 + R1). That is the difference this list
/// draws: a code here reads as "by owner appointment", never as a code the
/// delegate can pass on.
const Set<String> kAppointmentOnlyPermissions = {
  'FINANCIAL_VIEW',
  'FINANCIAL_SETTLEMENT_APPROVE',
  'FINANCIAL_TOPUP_APPROVE',
  'FINANCIAL_WALLET_MANAGE',
  'FINANCIAL_COLLECT',
};

/// Whether [code] reaches a delegate only through an owner appointment right.
bool isAppointmentPermission(String code) =>
    kAppointmentOnlyPermissions.contains(code);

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
