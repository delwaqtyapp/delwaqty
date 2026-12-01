import 'dart:async';

import 'package:delwaqty/domain/entities/user.dart';

abstract class ProfileRepository {
  Future<User> getProfile(String userId);
  Future<User> updateProfile({
    required String userId,
    required Map<String, dynamic> data,
  });
  Future<User> updateDateOfBirth({
    required String userId,
    required DateTime? dateOfBirth,
  });

  /// Adds or changes the member's own phone number (unverified, not a
  /// login identifier). Throws when the number is invalid or taken.
  Future<User> setContactPhone({required String userId, required String phone});
  Future<String> uploadAvatar({
    required String userId,
    required List<int> bytes,
    required String fileName,
  });
  Future<String> uploadDocument({
    required String userId,
    required List<int> bytes,
    required String fileName,
    String folder = 'documents',
  });
  Future<void> reapplyVerification({
    required String userId,
    required String idCardUrl,
    required String profilePhotoUrl,
  });
  Stream<User> watchProfile(String userId);
}
