import 'package:freezed_annotation/freezed_annotation.dart';

part 'region.freezed.dart';
part 'region.g.dart';

enum RegionType {
  country('country'),
  governorate('governorate'),
  markaz('markaz'),
  district('district'),
  city('city'),
  village('village'),
  newCity('new_city'),
  area('area'),
  ezba('ezba'),
  nagaa('nagaa');

  const RegionType(this.code);

  final String code;

  static RegionType fromCode(String? code) => RegionType.values.firstWhere(
    (t) => t.code == code,
    orElse: () => RegionType.village,
  );
}

enum RegionPreferenceSource {
  detected('detected'),
  manual('manual'),
  verified('verified');

  const RegionPreferenceSource(this.code);

  final String code;

  static RegionPreferenceSource fromCode(String? code) =>
      RegionPreferenceSource.values.firstWhere(
        (s) => s.code == code,
        orElse: () => RegionPreferenceSource.detected,
      );
}

@freezed
abstract class Region with _$Region {
  const factory Region({
    required String id,
    required String code,
    String? parentRegionId,
    @Default('EG') String countryCode,
    required RegionType type,
    required String nameAr,
    String? nameEn,
    @Default(true) bool isActive,
    Map<String, dynamic>? metadata,
    required DateTime createdAt,
    DateTime? updatedAt,
  }) = _Region;

  factory Region.fromJson(Map<String, dynamic> json) => _$RegionFromJson(json);

  const Region._();

  String displayName(String language) =>
      language == 'ar' ? nameAr : (nameEn ?? nameAr);

  List<String> get aliases =>
      (metadata?['aliases'] as List<dynamic>?)?.cast<String>() ?? const [];
}

@freezed
abstract class UserRegionPreference with _$UserRegionPreference {
  const factory UserRegionPreference({
    required String userId,
    required String regionId,
    required RegionPreferenceSource source,
    required DateTime updatedAt,
  }) = _UserRegionPreference;

  factory UserRegionPreference.fromJson(Map<String, dynamic> json) =>
      _$UserRegionPreferenceFromJson(json);
}

class RegionException implements Exception {
  const RegionException(this.message, {this.code});
  final String message;

  /// The server's refusal code when the failure came from an RPC that answered
  /// one, e.g. 'REGION_INVALID' or 'SOURCE_NOT_ALLOWED'. Null for transport and
  /// parsing failures. The caller decides what a member is shown; the code is
  /// kept so the two cases do not have to be recovered from the message.
  final String? code;

  @override
  String toString() => 'RegionException: $message';
}
