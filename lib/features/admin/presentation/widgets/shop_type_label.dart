import 'package:flutter/material.dart';

import 'package:delwaqty/l10n/app_localizations.dart';

/// Localized name for a shop-type code. The 29 cashier types reuse
/// the customer type keys where they exist (the same words the
/// merchant sees on the customer side); pharmacy, juice shop,
/// prepared food and general store carry their own keys. Codes
/// outside the cashier list (a merchant's current type can be
/// `other`, `appliances`, `fitness`, `gas` or `carwash`) reuse
/// their customer keys too. A code with no known name falls back to
/// the code itself — a retired server value must still render as
/// something truthful instead of crashing the queue.
String shopTypeLabel(AppLocalizations l10n, String code) {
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
    'appliances' => l10n.typeAppliances,
    'fitness' => l10n.typeFitness,
    'gas' => l10n.typeGas,
    'carwash' => l10n.typeCarwash,
    'other' => l10n.typeOther,
    _ => code,
  };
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
