import 'package:delwaqty/features/customer/home_services/domain/entities/pharmacy.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';

/// What kind of row this is.
///
/// The Services directory shows two shapes: a licensed pharmacy, which is a
/// place with an address and a phone, and a service provider, which is a
/// person or a workshop that also takes bookings.
enum ServiceDirectoryKind { pharmacy, service }

/// One row of the Services directory.
///
/// Deliberately flat: both cards read the same fields and the list sorts one
/// kind against the other by distance, so a shared shape keeps the sort, the
/// empty state and the "call" rule in one place. A pharmacy row comes from
/// [Pharmacy] (1407's view); a service row from [ServiceProvider].
class ServiceDirectoryEntry {
  const ServiceDirectoryEntry({
    required this.kind,
    required this.id,
    required this.name,
    this.address,
    this.phone,
    this.latitude,
    this.longitude,
    this.isOpen = false,
    this.categoryType,
  });

  factory ServiceDirectoryEntry.fromPharmacy(Pharmacy pharmacy) {
    return ServiceDirectoryEntry(
      kind: ServiceDirectoryKind.pharmacy,
      id: pharmacy.id,
      name: pharmacy.name,
      address: pharmacy.address,
      phone: pharmacy.phone,
      latitude: pharmacy.latitude,
      longitude: pharmacy.longitude,
      isOpen: pharmacy.isOpen,
    );
  }

  factory ServiceDirectoryEntry.fromProvider(ServiceProvider provider) {
    return ServiceDirectoryEntry(
      kind: ServiceDirectoryKind.service,
      id: provider.id,
      name: provider.name,
      // A provider's address is the city it works in: the directory row shows
      // a pin and that city, which is what the approved frame draws.
      address: provider.city,
      // No number: service_providers carries no phone column today, so a
      // service card offers the call button only when one arrives here. The
      // pharmacy path is the one with a number (1407's view).
      phone: null,
      latitude: provider.latitude,
      longitude: provider.longitude,
      isOpen: provider.isAvailable,
      categoryType: provider.categoryType,
    );
  }

  final ServiceDirectoryKind kind;
  final String id;
  final String name;
  final String? address;
  final String? phone;
  final double? latitude;
  final double? longitude;

  /// For a pharmacy this is 1407's effective open state (the shop's busy
  /// window already applied); for a provider it is `is_available`.
  final bool isOpen;

  /// The trade, for the icon and the label on a service row. Null on a
  /// pharmacy row.
  final ServiceCategoryType? categoryType;

  bool get isPharmacy => kind == ServiceDirectoryKind.pharmacy;

  bool get hasLocation => latitude != null && longitude != null;

  bool get canCall => phone != null && phone!.trim().isNotEmpty;
}
