import 'package:delwaqty/l10n/app_localizations.dart';

/// Readable commission rule name; never prints an account id.
String commissionEntityLabel(
  AppLocalizations l10n,
  String entityType,
  String key,
) {
  switch (entityType) {
    case 'account_type':
      return switch (key) {
        'customer' => l10n.commissionAccountCustomer,
        'admin' => l10n.commissionAccountAdmin,
        'driver' => l10n.commissionAccountDriver,
        'provider' => l10n.commissionAccountProvider,
        'merchant' => l10n.commissionAccountMerchant,
        _ => key,
      };
    case 'service_category':
      return switch (key) {
        'restaurant' => l10n.commissionCategoryRestaurant,
        'grocery' => l10n.commissionCategoryGrocery,
        'marketplace' => l10n.commissionCategoryMarketplace,
        'plumbing' => l10n.commissionCategoryPlumbing,
        'electrical' => l10n.commissionCategoryElectrical,
        'cleaning' => l10n.commissionCategoryCleaning,
        _ => key,
      };
    case 'service_type':
      return switch (key) {
        'courier' => l10n.commissionServiceTypeCourier,
        'document_delivery' => l10n.commissionServiceTypeDocumentDelivery,
        'flower_delivery' => l10n.commissionServiceTypeFlowerDelivery,
        'food_delivery' => l10n.commissionServiceTypeFoodDelivery,
        'grocery_delivery' => l10n.commissionServiceTypeGroceryDelivery,
        'marketplace_delivery' => l10n.commissionServiceTypeMarketplaceDelivery,
        'package_delivery' => l10n.commissionServiceTypePackageDelivery,
        'retail_delivery' => l10n.commissionServiceTypeRetailDelivery,
        'ride' => l10n.commissionServiceTypeRide,
        _ => key,
      };
    case 'account':
      return l10n.commissionSpecificAccount;
    default:
      return key.replaceAll('_', ' ');
  }
}
