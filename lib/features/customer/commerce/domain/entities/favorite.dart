import 'package:freezed_annotation/freezed_annotation.dart';

part 'favorite.freezed.dart';
part 'favorite.g.dart';

enum FavoriteType {
  @JsonValue('merchant')
  merchant,
  @JsonValue('product')
  product,
  @JsonValue('provider')
  provider,

  /// A captain a customer kept after a delivered order (545). Its own list is
  /// served by my_favorite_captains(); there is no customer UI for it yet, but
  /// the type must exist so a driver row is never read as a merchant one.
  @JsonValue('driver')
  driver,
}

@freezed
abstract class Favorite with _$Favorite {
  const factory Favorite({
    required String id,
    required String targetId,
    required FavoriteType type,
    required DateTime createdAt,
  }) = _Favorite;

  factory Favorite.fromJson(Map<String, dynamic> json) =>
      _$FavoriteFromJson(json);
}
