import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/nearby_merchant.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/data/repositories/category_repository_impl.dart';
import 'package:delwaqty/data/repositories/cached_service_booking_repository.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';

final nearbyMerchantsProvider = FutureProvider<List<Merchant>>((ref) async {
  final repo = ref.watch(merchantRepositoryProvider);
  return repo.getMerchants();
});

/// Shops around the user from the server (789), in the order it returns them.
///
/// Empty when there is no position: the caller then keeps the client-side list,
/// so a guest who never placed himself never gets an empty screen. Also empty
/// when the call fails, for the same reason - the list falls back rather than
/// erroring. Nothing auth-only is touched here: no favorites, no session.
final nearbyShopsProvider = FutureProvider<List<NearbyMerchant>>((ref) async {
  final origin = await ref.watch(discoveryOriginProvider.future);
  if (origin == null) return const <NearbyMerchant>[];
  if (!hasCoordinates(origin.latitude, origin.longitude)) {
    return const <NearbyMerchant>[];
  }
  try {
    return await ref
        .watch(merchantRepositoryProvider)
        .getNearbyMerchants(
          latitude: origin.latitude,
          longitude: origin.longitude,
        );
  } catch (_) {
    return const <NearbyMerchant>[];
  }
});

final activeCategoriesProvider = FutureProvider<List<PlatformCategory>>((
  ref,
) async {
  final repo = ref.watch(platformCategoryRepositoryProvider);
  return repo.getActiveCategories();
});

enum DiscoveryMode { nearby, recommended, popular, favorites }

/// Default tab is الأعلى تقييماً (Founder-approved image
/// 2026-12-11 16:58 EET); nearby placement still supplies the
/// distance labels on the cards.
final discoveryModeProvider = StateProvider<DiscoveryMode>(
  (_) => DiscoveryMode.recommended,
);

/// A discovery entry: either a marketplace merchant (restaurant,
/// grocery...) or a real booking service provider (doctor, barber, nurse,
/// teacher...). Both render as the same full-width list card under the
/// "اكتشف بالقرب منك" section so every actual service in the app shows up.
sealed class DiscoveryEntry {
  const DiscoveryEntry();
}

class MerchantDiscoveryEntry extends DiscoveryEntry {
  const MerchantDiscoveryEntry(this.merchant);
  final Merchant merchant;
}

/// A shop from `nearby_merchants` (789): the server already ordered these and
/// computed their distance, so the list renders them as they arrive.
class NearbyShopDiscoveryEntry extends DiscoveryEntry {
  const NearbyShopDiscoveryEntry(this.shop);
  final NearbyMerchant shop;
}

class ProviderDiscoveryEntry extends DiscoveryEntry {
  const ProviderDiscoveryEntry(this.provider);
  final ServiceProvider provider;
}

const _bookingPriority = [
  ServiceCategoryType.doctor,
  ServiceCategoryType.nurse,
  ServiceCategoryType.teacher,
  ServiceCategoryType.barber,
  ServiceCategoryType.plumbing,
  ServiceCategoryType.electrical,
  ServiceCategoryType.carpentry,
  ServiceCategoryType.painting,
  ServiceCategoryType.cleaning,
  ServiceCategoryType.acMaintenance,
  ServiceCategoryType.pipeChange,
  ServiceCategoryType.plastering,
  ServiceCategoryType.carpetCleaning,
  ServiceCategoryType.dishRepair,
  ServiceCategoryType.pestControl,
  ServiceCategoryType.applianceRepair,
];

int _bookingRank(ServiceCategoryType type) {
  final i = _bookingPriority.indexOf(type);
  return i == -1 ? _bookingPriority.length : i;
}

/// The customer's favorite shops, newest favorite first. A favorite whose
/// merchant can no longer be loaded (deleted or hidden) is skipped.
Future<List<DiscoveryEntry>> favoriteMerchantEntries({
  required List<Favorite> favorites,
  required Future<Merchant?> Function(String id) loadMerchant,
}) async {
  final ids = <String>{
    for (final f in favorites)
      if (f.type == FavoriteType.merchant) f.targetId,
  };
  final merchants = await Future.wait([
    for (final id in ids)
      loadMerchant(id).then<Merchant?>((m) => m, onError: (_) => null),
  ]);
  return [
    for (final m in merchants)
      if (m != null) MerchantDiscoveryEntry(m),
  ];
}

/// Every merchant and booking provider the discovery list can show, before
/// any mode filter or distance rule.
final discoveryBaseEntriesProvider = FutureProvider<List<DiscoveryEntry>>((
  ref,
) async {
  final repo = ref.watch(merchantRepositoryProvider);
  final serviceRepo = ref.watch(cachedServiceBookingRepositoryProvider);
  final merchantsFuture = repo.getMerchants(limit: 50);
  final providersFuture = serviceRepo.getProviders();
  final merchants = await merchantsFuture;
  final providers = await providersFuture;

  final entries = <DiscoveryEntry>[
    for (final m in merchants) MerchantDiscoveryEntry(m),
  ];
  final sortedProviders = [...providers]
    ..sort(
      (a, b) =>
          _bookingRank(a.categoryType).compareTo(_bookingRank(b.categoryType)),
    );
  entries.addAll([for (final p in sortedProviders) ProviderDiscoveryEntry(p)]);
  return entries;
});

final discoveryEntriesProvider = FutureProvider<List<DiscoveryEntry>>((
  ref,
) async {
  final mode = ref.watch(discoveryModeProvider);

  if (mode == DiscoveryMode.favorites) {
    final repo = ref.watch(merchantRepositoryProvider);
    return favoriteMerchantEntries(
      favorites: await ref
          .watch(favoriteRepositoryProvider)
          .getFavorites(type: FavoriteType.merchant),
      loadMerchant: repo.getMerchantById,
    );
  }

  final entries = [...await ref.watch(discoveryBaseEntriesProvider.future)];

  switch (mode) {
    case DiscoveryMode.favorites:
      return const <DiscoveryEntry>[]; // handled above
    case DiscoveryMode.nearby:
      // Inside the radius first, nearest first; see placeByDistance.
      return (await ref.watch(discoveryPlacementProvider.future)).entries;
    case DiscoveryMode.recommended:
      final rated = entries.where((e) {
        if (e is MerchantDiscoveryEntry) return e.merchant.rating >= 4.0;
        if (e is ProviderDiscoveryEntry) return e.provider.rating >= 4.0;
        return false;
      }).toList();
      // Never an empty home: with nothing rated 4.0+ yet, the tab
      // still shows the best-rated entries that exist.
      final pool = rated.isEmpty ? entries : rated;
      pool.sort((a, b) {
        final ra = a is MerchantDiscoveryEntry
            ? a.merchant.rating
            : (a as ProviderDiscoveryEntry).provider.rating;
        final rb = b is MerchantDiscoveryEntry
            ? b.merchant.rating
            : (b as ProviderDiscoveryEntry).provider.rating;
        return rb.compareTo(ra);
      });
      return pool.take(20).toList();
    case DiscoveryMode.popular:
      final featured = entries.where((e) {
        if (e is MerchantDiscoveryEntry) return e.merchant.isFeatured;
        if (e is ProviderDiscoveryEntry) return e.provider.ratingCount >= 3;
        return false;
      }).toList();
      if (featured.length >= 6) return featured.take(20).toList();
      entries.sort((a, b) {
        final ra = a is MerchantDiscoveryEntry
            ? a.merchant.ratingCount
            : (a as ProviderDiscoveryEntry).provider.ratingCount;
        final rb = b is MerchantDiscoveryEntry
            ? b.merchant.ratingCount
            : (b as ProviderDiscoveryEntry).provider.ratingCount;
        return rb.compareTo(ra);
      });
      return entries.take(20).toList();
  }
});
