import 'package:flutter/material.dart';

import 'package:delwaqty/l10n/app_localizations.dart';

/// Localized name for a shop-type code. Unknown codes are humanized instead of
/// showing the raw database key.
String shopTypeLabel(AppLocalizations l10n, String code) {
  return registeredShopTypeLabel(l10n, code) ??
      humanizeShopTypeCode(l10n, code);
}

/// The current `shop_types` seed has 46 keys, all covered below. The switch has
/// 48 arms because `market` and `appliances` remain pending a separate decision
/// recorded in the handoff document. A seed-derived test requires every newly
/// seeded key to gain an explicit arm before it can reach the humanizing fallback.
String? registeredShopTypeLabel(AppLocalizations l10n, String code) {
  return switch (code) {
    'grocery' => l10n.typeGrocery,
    'supermarket' => l10n.typeSupermarket,
    'restaurant' => l10n.typeRestaurant,
    'cafe' => l10n.typeCafe,
    'bakery' => l10n.typeBakery,
    'sweets' => l10n.typeSweets,
    'butcher' => l10n.typeButcher,
    'meat' => l10n.typeMeat,
    'seafood' => l10n.typeSeafood,
    'vegetables' => l10n.typeVegetables,
    'fruits' => l10n.typeFruits,
    'dairy' => l10n.typeDairy,
    'spices' => l10n.typeSpices,
    'juice_shop' => l10n.typeJuiceShop,
    'food' => l10n.typeFood,
    'pharmacy' => l10n.typePharmacy,
    'electronics' => l10n.typeElectronics,
    'mobile' => l10n.typeMobile,
    'fashion' => l10n.typeFashion,
    'clothing' => l10n.typeClothing,
    'shoes' => l10n.typeShoes,
    'accessories' => l10n.typeAccessories,
    'perfumes' => l10n.typePerfumes,
    'flowers' => l10n.typeFlowers,
    'petShop' => l10n.typePetShop,
    'furniture' => l10n.typeFurniture,
    'home' => l10n.typeHome,
    'advertising' => l10n.typeAdvertising,
    'general' => l10n.typeGeneral,
    'market' => l10n.market,
    'appliances' => l10n.typeAppliances,
    'fitness' => l10n.typeFitness,
    'gas' => l10n.typeGas,
    'carwash' => l10n.typeCarwash,
    'service' => l10n.servicesSection,
    'home_services' => l10n.workSvcHomeServices,
    'plumbing' => l10n.workSvcPlumbing,
    'electrical' => l10n.workSvcElectrical,
    'cleaning' => l10n.workSvcCleaning,
    'handyman' => l10n.workSvcHandyman,
    'carpentry' => l10n.workSvcCarpentry,
    'ac_maintenance' => l10n.workSvcAcMaintenance,
    'painting' => l10n.workSvcPainting,
    'pest_control' => l10n.workSvcPestControl,
    'appliance_repair' => l10n.workSvcApplianceRepair,
    'doctor' => l10n.workSvcDoctor,
    'clinic' => l10n.workSvcClinic,
    'other' => l10n.typeOther,
    _ => null,
  };
}

/// Turns an unregistered or future code into visible words rather than the raw
/// key. Known 1387 registry values use localized labels in [shopTypeLabel].
String humanizeShopTypeCode(AppLocalizations l10n, String code) {
  final trimmed = code.trim();
  if (trimmed.isEmpty) return l10n.unknown;
  final words = trimmed
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (match) => '${match[1]} ${match[2]}',
      )
      .replaceAll(RegExp(r'[_-]+'), ' ')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty);
  return words
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

/// Picker icon for a shop-type code, matching the customer type
/// chips where the type exists there.
IconData shopTypeIcon(String code) {
  return switch (code) {
    'grocery' => Icons.local_grocery_store_rounded,
    'supermarket' => Icons.shopping_cart_rounded,
    'restaurant' => Icons.restaurant_rounded,
    'cafe' => Icons.coffee_rounded,
    'bakery' => Icons.bakery_dining_rounded,
    'sweets' => Icons.cake_rounded,
    'butcher' => Icons.outdoor_grill_rounded,
    'meat' => Icons.set_meal_rounded,
    'seafood' => Icons.phishing_rounded,
    'vegetables' => Icons.grass_rounded,
    'fruits' => Icons.eco_rounded,
    'dairy' => Icons.water_drop_rounded,
    'spices' => Icons.rice_bowl_rounded,
    'juice_shop' => Icons.local_drink_rounded,
    'food' => Icons.fastfood_rounded,
    'pharmacy' => Icons.local_pharmacy_rounded,
    'electronics' => Icons.devices_rounded,
    'mobile' => Icons.phone_iphone_rounded,
    'fashion' => Icons.checkroom_rounded,
    'clothing' => Icons.dry_cleaning_rounded,
    'shoes' => Icons.directions_run_rounded,
    'accessories' => Icons.diamond_rounded,
    'perfumes' => Icons.spa_rounded,
    'flowers' => Icons.local_florist_rounded,
    'petShop' => Icons.pets_rounded,
    'furniture' => Icons.chair_rounded,
    'home' => Icons.home_repair_service_rounded,
    'advertising' => Icons.campaign_rounded,
    'general' => Icons.storefront_rounded,
    _ => Icons.store_rounded,
  };
}
