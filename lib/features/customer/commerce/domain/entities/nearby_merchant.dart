import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';

/// One row of `nearby_merchants` (789): the shop as the server already placed
/// it for this position, with the distance it computed and the product
/// categories it sells.
///
/// Deliberately not [Merchant]: that entity requires `createdAt`, carries no
/// categories, and its distance would have to be recomputed on the client.
/// Here `distanceKm` comes from the server so the list and the map agree.
class NearbyMerchant {
  const NearbyMerchant({
    required this.id,
    required this.name,
    required this.type,
    this.description,
    this.logoUrl,
    this.coverUrl,
    this.address,
    this.latitude,
    this.longitude,
    this.rating = 0,
    this.totalReviews = 0,
    this.deliveryFee,
    this.minOrder,
    this.deliveryTimeMin,
    this.isOpen = false,
    this.isFeatured = false,
    this.distanceKm = 0,
    this.categories = const <String>[],
  });

  final String id;
  final String name;
  final MerchantType type;
  final String? description;
  final String? logoUrl;
  final String? coverUrl;
  final String? address;
  final double? latitude;
  final double? longitude;
  final double rating;
  final int totalReviews;
  final double? deliveryFee;
  final double? minOrder;
  final int? deliveryTimeMin;
  final bool isOpen;
  final bool isFeatured;

  /// Straight-line kilometres from the position the list was asked for.
  final double distanceKm;

  /// Product category names, already in the user's language from the server.
  final List<String> categories;

  static double? _num(Object? value) => value is num ? value.toDouble() : null;

  factory NearbyMerchant.fromJson(Map<String, dynamic> json) {
    return NearbyMerchant(
      id: json['id'] as String,
      name: (json['name'] as String?) ?? '',
      type: MerchantType.values.firstWhere(
        (value) => value.name == json['type'],
        orElse: () => MerchantType.other,
      ),
      description: json['description'] as String?,
      logoUrl: json['logo_url'] as String?,
      coverUrl: json['cover_url'] as String?,
      address: json['address'] as String?,
      latitude: _num(json['latitude']),
      longitude: _num(json['longitude']),
      rating: _num(json['rating']) ?? 0,
      totalReviews: (json['total_reviews'] as num?)?.toInt() ?? 0,
      deliveryFee: _num(json['delivery_fee']),
      minOrder: _num(json['min_order']),
      deliveryTimeMin: (json['delivery_time_min'] as num?)?.toInt(),
      isOpen: json['is_open'] == true,
      isFeatured: json['is_featured'] == true,
      distanceKm: _num(json['distance_km']) ?? 0,
      categories: switch (json['categories']) {
        final List<dynamic> list => [
          for (final value in list)
            if (value is String && value.trim().isNotEmpty) value,
        ],
        _ => const <String>[],
      },
    );
  }
}
