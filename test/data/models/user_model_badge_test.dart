import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/data/models/user_model.dart';

Map<String, dynamic> _row({bool? badge}) => {
  'id': 'u1',
  'email': 'a@b.co',
  'role': 'driver',
  'user_type': 'driver',
  'verification_status': 'approved',
  'created_at': '2026-01-01T00:00:00Z',
  if (badge != null) 'verified_badge': badge,
};

void main() {
  test('approved to operate does not imply the verified badge', () {
    final u = UserModel.fromSupabase(_row()).toEntity();
    expect(u.verificationStatus.isApproved, isTrue);
    expect(u.verifiedBadge, isFalse);
  });

  test('the badge comes only from verified_badge', () {
    expect(
      UserModel.fromSupabase(_row(badge: true)).toEntity().verifiedBadge,
      isTrue,
    );
    expect(
      UserModel.fromSupabase(_row(badge: false)).toEntity().verifiedBadge,
      isFalse,
    );
  });

  test('client writes never send the badge', () {
    final m = UserModel.fromSupabase(_row(badge: true));
    expect(m.toInsertJson().containsKey('verified_badge'), isFalse);
    expect(m.toUpdateJson().containsKey('verified_badge'), isFalse);
  });
}
