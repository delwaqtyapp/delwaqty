import 'package:delwaqty/features/admin/location_tracking/domain/entities/location_update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> row({
    Object? id = 'row-1',
    Object? userId = 'user-1',
    Object? latitude = 30.0,
    Object? longitude = 31.0,
    Object? recordedAt = '2026-12-02T10:00:00Z',
  }) => {
    'id': id,
    'user_id': userId,
    'latitude': latitude,
    'longitude': longitude,
    'recorded_at': recordedAt,
  };

  test('tryFromJson parses a complete row', () {
    final u = LocationUpdate.tryFromJson(row());
    expect(u, isNotNull);
    expect(u!.userId, 'user-1');
    expect(u.latitude, 30.0);
    expect(u.isMoving, isFalse);
  });

  test('tryFromJson returns null instead of throwing on partial rows', () {
    expect(LocationUpdate.tryFromJson(row(id: null)), isNull);
    expect(LocationUpdate.tryFromJson(row(userId: null)), isNull);
    expect(LocationUpdate.tryFromJson(row(latitude: null)), isNull);
    expect(LocationUpdate.tryFromJson(row(longitude: 'not-a-number')), isNull);
    expect(LocationUpdate.tryFromJson(row(recordedAt: 'not-a-date')), isNull);
    expect(LocationUpdate.tryFromJson(const {}), isNull);
  });

  test('fromJson still throws on a malformed row (strict callers)', () {
    expect(
      () => LocationUpdate.fromJson(row(latitude: null)),
      throwsA(anything),
    );
  });
}
