import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/customer/home_services/data/datasources/supabase_pharmacy_data_source.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/features/customer/home_services/domain/repositories/service_booking_repository.dart';

/// The Services directory: pharmacies (1407) and service providers (the
/// booking repository) in one distance-ordered list.
///
/// Two sources, one order. The approved frame draws one list, so the sort
/// cannot live in either source: it is here, and it is the same rule for
/// both - nearest first, entries with no coordinates last, name as the
/// tie-break so the order is stable between loads.
class ServiceDirectoryRepository {
  ServiceDirectoryRepository({
    required SupabasePharmacyDataSource pharmacies,
    required ServiceBookingRepository providers,
  }) : _pharmacies = pharmacies,
       _providers = providers;

  final SupabasePharmacyDataSource _pharmacies;
  final ServiceBookingRepository _providers;

  Future<List<ServiceDirectoryEntry>> load({
    double? latitude,
    double? longitude,
  }) async {
    final rows = await Future.wait<List<ServiceDirectoryEntry>>([
      _pharmacies.getPharmacies().then(
        (list) => list.map(ServiceDirectoryEntry.fromPharmacy).toList(),
      ),
      _providers.getProviders().then(
        (list) => list.map(ServiceDirectoryEntry.fromProvider).toList(),
      ),
    ]);

    final all = <ServiceDirectoryEntry>[...rows[0], ...rows[1]];
    all.sort((a, b) => _compare(a, b, latitude, longitude));
    return all;
  }

  int _compare(
    ServiceDirectoryEntry a,
    ServiceDirectoryEntry b,
    double? latitude,
    double? longitude,
  ) {
    final da = _distanceKm(a, latitude, longitude);
    final db = _distanceKm(b, latitude, longitude);
    if (da != null && db != null) {
      final byDistance = da.compareTo(db);
      if (byDistance != 0) return byDistance;
    } else if (da != null) {
      return -1;
    } else if (db != null) {
      return 1;
    }
    return a.name.compareTo(b.name);
  }

  /// Null when either end has no coordinates: those rows go last rather than
  /// being guessed to the middle.
  double? _distanceKm(
    ServiceDirectoryEntry entry,
    double? latitude,
    double? longitude,
  ) {
    if (latitude == null || longitude == null || !entry.hasLocation) {
      return null;
    }
    const earthRadiusKm = 6371.0;
    final dLat = _radians(entry.latitude! - latitude);
    final dLon = _radians(entry.longitude! - longitude);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_radians(latitude)) *
            math.cos(_radians(entry.latitude!)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return earthRadiusKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  double _radians(double degrees) => degrees * math.pi / 180.0;
}

final serviceDirectoryRepositoryProvider = Provider<ServiceDirectoryRepository>(
  (ref) => ServiceDirectoryRepository(
    pharmacies: ref.watch(supabasePharmacyDataSourceProvider),
    providers: ref.watch(serviceBookingRepositoryProvider),
  ),
);
