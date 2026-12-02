import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Localized label for a db role string.
///
/// M7: the server returns the full vocabulary (super_admin,
/// country_admin, governorate_admin, center_admin, village_admin,
/// admin, owner) and the UI used to show raw codes or only
/// owner/admin. [AdminRole.fromDb] folds super_admin into owner, so a
/// stored super_admin filters and labels as owner.
String adminRoleLabel(AppLocalizations l10n, String dbRole) {
  return switch (AdminRole.fromDb(dbRole)) {
    AdminRole.owner => l10n.adminMgmtRoleOwner,
    AdminRole.countryAdmin => l10n.adminMgmtRoleCountryAdmin,
    AdminRole.governorateAdmin => l10n.adminMgmtRoleGovernorateAdmin,
    AdminRole.centerAdmin => l10n.adminMgmtRoleCenterAdmin,
    AdminRole.villageAdmin => l10n.adminMgmtRoleVillageAdmin,
    AdminRole.admin => l10n.adminMgmtRoleAdmin,
  };
}
