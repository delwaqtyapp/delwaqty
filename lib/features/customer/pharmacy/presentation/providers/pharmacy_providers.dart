import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/customer/pharmacy/data/datasources/remote/supabase_pharmacy_data_source.dart';
import 'package:delwaqty/features/customer/home/domain/discovery_distance.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/pharmacy/data/repositories/pharmacy_repository_impl.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/pharmacy_placement.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/repositories/pharmacy_repository.dart';

final pharmacyRepositoryProvider = Provider<PharmacyRepository>(
  (ref) =>
      PharmacyRepositoryImpl(ref.watch(supabasePharmacyDataSourceProvider)),
);

/// Every active pharmacy the platform lists.
final pharmaciesProvider = FutureProvider<List<Pharmacy>>(
  (ref) => ref.watch(pharmacyRepositoryProvider).getPharmacies(),
);

/// The directory placed around the customer: nearest first, inside the
/// platform discovery radius, widened to the nearest few when nothing is
/// close. Re-placed as soon as a location fix arrives, so the list opens
/// immediately instead of waiting on the permission prompt.
final pharmacyPlacementProvider = FutureProvider<PharmacyPlacement>((
  ref,
) async {
  final radius =
      ref.watch(discoveryRadiusKmProvider).asData?.value ??
      kDefaultDiscoveryRadiusKm;
  final origin = ref.watch(userLocationProvider).value;
  final pharmacies = await ref.watch(pharmaciesProvider.future);
  return placePharmaciesByDistance(
    pharmacies: pharmacies,
    originLat: origin?.latitude,
    originLon: origin?.longitude,
    radiusKm: radius,
  );
});

/// One pharmacy for its own page, read by id so a deep link works without the
/// directory ever having been opened.
final pharmacyByIdProvider = FutureProvider.family<Pharmacy?, String>(
  (ref, id) => ref.watch(pharmacyRepositoryProvider).getPharmacyById(id),
);
