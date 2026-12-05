import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/data/repositories/category_repository_impl.dart';
import 'package:delwaqty/data/repositories/cached_service_booking_repository.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

final nearbyMerchantsProvider = FutureProvider<List<Merchant>>((ref) async {
  final repo = ref.watch(merchantRepositoryProvider);
  return repo.getMerchants();
});

final activeCategoriesProvider = FutureProvider<List<PlatformCategory>>((
  ref,
) async {
  final repo = ref.watch(platformCategoryRepositoryProvider);
  return repo.getActiveCategories();
});

enum DiscoveryMode { nearby, recommended, popular, favorites }

final discoveryModeProvider = StateProvider<DiscoveryMode>(
  (_) => DiscoveryMode.nearby,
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
      rated.sort((a, b) {
        final ra = a is MerchantDiscoveryEntry
            ? a.merchant.rating
            : (a as ProviderDiscoveryEntry).provider.rating;
        final rb = b is MerchantDiscoveryEntry
            ? b.merchant.rating
            : (b as ProviderDiscoveryEntry).provider.rating;
        return rb.compareTo(ra);
      });
      return rated.take(20).toList();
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

/// A merchant in the «الأعلى تقييماً في منطقتك» ranking. The rating and the
/// count come from the `top_rated_merchants` RPC, which recomputes them from
/// the reviews table on every call — never from the stored
/// `merchants.rating` / `total_reviews` columns (V1-047 fake 5.0).
class TopRatedMerchant {
  const TopRatedMerchant({
    required this.id,
    required this.name,
    required this.type,
    required this.imageUrl,
    required this.rating,
    required this.reviewCount,
    required this.deliveredOrders,
    required this.distanceKm,
    required this.isOpen,
    required this.deliveryFee,
  });

  factory TopRatedMerchant.fromRow(Map<String, dynamic> row) {
    return TopRatedMerchant(
      id: row['merchant_id'] as String,
      name: row['name'] as String? ?? '',
      type: row['type'] as String? ?? '',
      imageUrl: row['image_url'] as String?,
      rating: (row['rating'] as num?)?.toDouble() ?? 0.0,
      reviewCount: (row['review_count'] as num?)?.toInt() ?? 0,
      deliveredOrders: (row['delivered_orders'] as num?)?.toInt() ?? 0,
      distanceKm: (row['distance_km'] as num?)?.toDouble() ?? 0.0,
      isOpen: row['is_open'] as bool? ?? false,
      deliveryFee: (row['delivery_fee'] as num?)?.toDouble() ?? 0.0,
    );
  }

  final String id;
  final String name;
  final String type;
  final String? imageUrl;
  final double rating;
  final int reviewCount;
  final int deliveredOrders;
  final double distanceKm;
  final bool isOpen;
  final double deliveryFee;
}

/// The top-rated merchants around the customer, ranked by the
/// `top_rated_merchants` RPC. Returns [] when the position is unknown or the
/// RPC fails — the section hides, the home page never breaks. Watching the
/// location provider re-runs this as soon as a fix arrives.
final topRatedMerchantsProvider =
    FutureProvider<List<TopRatedMerchant>>((ref) async {
  final radius = await ref.watch(discoveryRadiusKmProvider.future);
  final locState = ref.read(userLocationProvider);
  final UserLocation? location;
  if (locState.hasValue) {
    location = locState.value;
  } else {
    location = null;
  }
  // Subscribed so a fix arriving later re-runs this provider.
  ref.watch(userLocationProvider);
  if (location == null) return const <TopRatedMerchant>[];
  try {
    final client = ref.read(supabaseClientProvider);
    final rows = await client.rpc(
      'top_rated_merchants',
      params: {
        'p_lat': location.latitude,
        'p_lon': location.longitude,
        'p_radius_km': radius,
      },
    ) as List<dynamic>;
    return rows
        .map((r) => TopRatedMerchant.fromRow(r as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return const <TopRatedMerchant>[];
  }
});
