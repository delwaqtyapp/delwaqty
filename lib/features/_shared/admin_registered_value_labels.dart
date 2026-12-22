import 'package:delwaqty/l10n/app_localizations.dart';

/// Localized labels for values the admin UI receives from registered database
/// domains. The corresponding tests derive each map's expected keys from the
/// current schema so a newly registered value cannot fall through unnoticed.
abstract final class AdminRegisteredValueLabels {
  static Map<String, String> escalationEntityTypes(AppLocalizations l10n) => {
    'complaint': l10n.complaint,
    'support_chat': l10n.supportChat,
  };

  static Map<String, String> sanctionTargetRoles(AppLocalizations l10n) => {
    'customer': l10n.customer,
    'driver': l10n.driver,
    'merchant': l10n.merchant,
    'provider': l10n.providerAdminLabel,
    'admin': l10n.admin,
    'delivery': l10n.delivery,
  };

  static Map<String, String> merchantStatuses(AppLocalizations l10n) => {
    'pending': l10n.pending,
    'active': l10n.active,
    'suspended': l10n.suspended,
    'rejected': l10n.rejected,
  };

  static Map<String, String> verificationUserTypes(AppLocalizations l10n) => {
    ..._commonAccountTypeLabels(l10n),
    'merchant_staff': l10n.merchantStaff,
  };

  static Map<String, String> userRoles(AppLocalizations l10n) =>
      _commonAccountTypeLabels(l10n);

  static Map<String, String> _commonAccountTypeLabels(AppLocalizations l10n) =>
      {
        'customer': l10n.customer,
        'merchant': l10n.merchant,
        'driver': l10n.driver,
        'provider': l10n.providerAdminLabel,
        'delivery': l10n.delivery,
        'admin': l10n.admin,
        'owner': l10n.owner,
        'super_admin': l10n.superAdmin,
        'country_admin': l10n.countryAdmin,
        'governorate_admin': l10n.governorateAdmin,
        'center_admin': l10n.centerAdmin,
        'village_admin': l10n.villageAdmin,
      };

  static Map<String, String> complaintStatuses(AppLocalizations l10n) => {
    'pending': l10n.pending,
    'investigating': l10n.inProgress,
    'escalated': l10n.escalated,
    'resolved': l10n.resolved,
    'rejected': l10n.rejected,
  };

  static Map<String, String> accountStatuses(AppLocalizations l10n) => {
    'active': l10n.active,
    'restricted': l10n.restrictAccount,
    'suspended': l10n.suspended,
    'banned': l10n.permanentBan,
    'deactivated': l10n.accountDeactivated,
  };

  static Map<String, String> userVerificationStatuses(AppLocalizations l10n) =>
      {
        'pending': l10n.pending,
        'approved': l10n.approved,
        'rejected': l10n.rejected,
      };

  static Map<String, String> attemptVerificationStatuses(
    AppLocalizations l10n,
  ) => {
    'pending': l10n.pending,
    'under_review': l10n.underReview,
    'approved': l10n.approved,
    'rejected': l10n.rejected,
  };

  /// The member-ops RPC uses `unverified` only as its COALESCE fallback for a
  /// null database value. It is not part of users.verification_status_check.
  static String userVerificationStatusLabel(
    AppLocalizations l10n,
    String value,
  ) => value == 'unverified'
      ? l10n.unverified
      : label(userVerificationStatuses(l10n), value);

  static String label(Map<String, String> labels, String value) =>
      labels[value] ?? value;
}
