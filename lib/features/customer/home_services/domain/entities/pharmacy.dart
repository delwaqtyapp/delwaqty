/// A pharmacy as the customer Services directory shows it (1407).
///
/// Seven fields, and that is the whole contract: the founder ruled on
/// 2026-12-19 that a pharmacy in Services is an address, a map point and a
/// phone number to call. Prices and ordering stay with the pharmacy, off the
/// platform, so nothing here carries a product, a price or a cart.
class Pharmacy {
  const Pharmacy({
    required this.id,
    required this.name,
    this.address,
    this.latitude,
    this.longitude,
    this.phone,
    this.isOpen = false,
  });

  factory Pharmacy.fromJson(Map<String, dynamic> json) {
    return Pharmacy(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      address: json['address'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      phone: json['phone'] as String?,
      isOpen: json['is_open'] as bool? ?? false,
    );
  }

  final String id;
  final String name;
  final String? address;
  final double? latitude;
  final double? longitude;
  final String? phone;

  /// The effective open state. The server already applied the shop's busy
  /// window (1407), so this answers "can the customer call now" and is not a
  /// stored flag the app has to interpret.
  final bool isOpen;

  /// A pharmacy without coordinates cannot be pinned on the map; its card
  /// still shows the address and the phone.
  bool get hasLocation => latitude != null && longitude != null;
}
