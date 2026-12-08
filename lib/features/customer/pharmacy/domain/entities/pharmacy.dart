import 'package:delwaqty/features/customer/pharmacy/domain/pharmacy_phone.dart';

/// A pharmacy as the customer app lists it: a counter to call, not a shop.
///
/// The customer calls the pharmacy, the pharmacy prices and dispenses at its
/// own counter and issues its own receipt, and the platform carries the sealed
/// package. So this entity deliberately carries no products, no prices and no
/// cart: everything here is what it takes to reach the pharmacy.
class Pharmacy {
  const Pharmacy({
    required this.id,
    required this.name,
    this.phone,
    this.address,
    this.latitude,
    this.longitude,
    this.logoUrl,
    this.isOpen = false,
  });

  factory Pharmacy.fromRow(Map<String, dynamic> row) {
    return Pharmacy(
      id: row['id'] as String,
      name: ((row['name'] as String?) ?? '').trim(),
      phone: (row['phone'] as String?)?.trim(),
      address: (row['address'] as String?)?.trim(),
      latitude: _coordinate(row['latitude']),
      longitude: _coordinate(row['longitude']),
      logoUrl: (row['logo_url'] as String?)?.trim(),
      isOpen: row['is_open'] == true,
    );
  }

  final String id;
  final String name;

  /// The number exactly as the pharmacy stored it, for display.
  final String? phone;
  final String? address;
  final double? latitude;
  final double? longitude;
  final String? logoUrl;
  final bool isOpen;

  /// The dialable form of [phone], or null when the stored value cannot be a
  /// phone number. Null is what turns the call action off.
  String? get dialNumber => dialablePharmacyNumber(phone);

  bool get hasPhone => dialNumber != null;
}

/// PostgREST hands numeric columns back as JSON numbers, but a cached or
/// hand-built row may carry the same value as a string. Both are read here so
/// a pharmacy is never dropped from the map for the shape of one field.
double? _coordinate(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}
