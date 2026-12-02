class LocationUpdate {
  const LocationUpdate({
    required this.id,
    required this.userId,
    required this.latitude,
    required this.longitude,
    this.accuracy,
    this.speed,
    this.heading,
    this.isMoving = false,
    required this.recordedAt,
  });

  factory LocationUpdate.fromJson(Map<String, dynamic> json) {
    final parsed = tryFromJson(json);
    if (parsed == null) {
      throw const FormatException(
        'LocationUpdate: missing id/user/coordinates/timestamp',
      );
    }
    return parsed;
  }

  /// Null-tolerant parse: one malformed/partial location row must not crash
  /// the whole live-tracking load (F4). Returns null for rows without an
  /// id, user, coordinates or a parseable timestamp.
  static LocationUpdate? tryFromJson(Map<String, dynamic> json) {
    // `is` checks, not `as` casts: a wrong-typed value must return null,
    // not throw a TypeError that would crash the whole list load.
    final id = json['id'] is String ? json['id'] as String : null;
    final userId = json['user_id'] is String ? json['user_id'] as String : null;
    final latitude = json['latitude'] is num
        ? (json['latitude'] as num).toDouble()
        : null;
    final longitude = json['longitude'] is num
        ? (json['longitude'] as num).toDouble()
        : null;
    final recordedAt = DateTime.tryParse('${json['recorded_at'] ?? ''}');
    if (id == null ||
        userId == null ||
        latitude == null ||
        longitude == null ||
        recordedAt == null) {
      return null;
    }
    return LocationUpdate(
      id: id,
      userId: userId,
      latitude: latitude,
      longitude: longitude,
      accuracy: json['accuracy'] is num
          ? (json['accuracy'] as num).toDouble()
          : null,
      speed: json['speed'] is num ? (json['speed'] as num).toDouble() : null,
      heading: json['heading'] is num
          ? (json['heading'] as num).toDouble()
          : null,
      isMoving: json['is_moving'] is bool ? json['is_moving'] as bool : false,
      recordedAt: recordedAt,
    );
  }

  final String id;
  final String userId;
  final double latitude;
  final double longitude;
  final double? accuracy;
  final double? speed;
  final double? heading;
  final bool isMoving;
  final DateTime recordedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'latitude': latitude,
    'longitude': longitude,
    'accuracy': accuracy,
    'speed': speed,
    'heading': heading,
    'is_moving': isMoving,
    'recorded_at': recordedAt.toIso8601String(),
  };
}
