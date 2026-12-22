import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:delwaqty/data/models/user_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/domain/repositories/user_repository.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/domain/enums/verification_status.dart';
import 'package:delwaqty/data/datasources/remote/supabase_auth_data_source.dart';
import 'package:delwaqty/data/datasources/remote/supabase_profile_data_source.dart';
import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/core/net/read_timeout.dart';

final userRepositoryImplProvider = Provider<UserRepositoryImpl>((ref) {
  return UserRepositoryImpl(
    ref.watch(supabaseAuthDataSourceProvider),
    ref.watch(supabaseProfileDataSourceProvider),
    ref.watch(loggerProvider),
  );
});

class UserRepositoryImpl implements UserRepository {
  UserRepositoryImpl(
    this._authDataSource,
    this._profileDataSource,
    this._logger,
  );

  final SupabaseAuthDataSource _authDataSource;
  final SupabaseProfileDataSource _profileDataSource;
  final AppLogger _logger;

  @override
  Future<User> getCurrentUser() async {
    try {
      final supabaseUser = _authDataSource.currentSupabaseUser;
      if (supabaseUser == null) {
        throw const AuthException(message: 'No authenticated user');
      }
      try {
        final model = await _profileDataSource
            .getProfile(supabaseUser.id)
            .withCustomerReadTimeout();
        return model.toEntity();
      } on TimeoutException {
        rethrow;
      } catch (e) {
        _logger.w(
          'Profile not found in users table for authenticated user: ${supabaseUser.id}. Creating default profile...',
        );
        final defaultModel = _buildDefaultModel(supabaseUser);
        final created = await _profileDataSource.createProfile(defaultModel);
        return created.toEntity();
      }
    } on AuthException {
      rethrow;
    } on TimeoutException {
      // The inner rethrow lands here. Without this the outer catch turns the
      // timeout into a ServerException and the screen reads "something went
      // wrong on our side" for a connection that never answered.
      rethrow;
    } catch (e) {
      _logger.e('Failed to get current user', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<User> getUserById(String id) async {
    try {
      try {
        final model = await _profileDataSource
            .getProfile(id)
            .withCustomerReadTimeout();
        return model.toEntity();
      } on TimeoutException {
        rethrow;
      } catch (e) {
        final supabaseUser = _authDataSource.currentSupabaseUser;
        if (supabaseUser != null && supabaseUser.id == id) {
          _logger.w(
            'Profile not found in users table for user by ID: $id (matches current user). Creating default profile...',
          );
          final defaultModel = _buildDefaultModel(supabaseUser);
          final created = await _profileDataSource.createProfile(defaultModel);
          return created.toEntity();
        }
        rethrow;
      }
    } on TimeoutException {
      rethrow;
    } catch (e) {
      _logger.e('Failed to get user by id: $id', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<User> updateUser({
    required String id,
    required Map<String, dynamic> data,
  }) async {
    try {
      final model = await _profileDataSource.updateProfile(
        userId: id,
        data: data,
      );
      return model.toEntity();
    } catch (e) {
      _logger.e('Failed to update user: $id', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<void> deleteUser(String id) async {
    try {
      await _profileDataSource.deleteProfile(id);
      _logger.i('User profile deleted: $id');
    } catch (e) {
      _logger.e('Failed to delete user: $id', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<void> updateLanguage({
    required String userId,
    required String language,
  }) async {
    try {
      await _profileDataSource.updateProfile(
        userId: userId,
        data: {'language': language},
      );
    } catch (e) {
      _logger.e('Failed to update language for: $userId', e);
      throw ServerException(message: e.toString());
    }
  }

  UserModel _buildDefaultModel(sb.User supabaseUser) {
    final metaType = supabaseUser.userMetadata?['user_type'] as String?;
    final userType = UserType.fromCode(metaType);
    final metaVerification =
        supabaseUser.userMetadata?['verification_status'] as String?;
    final verificationStatus =
        metaVerification != null &&
            VerificationStatus.fromCode(metaVerification) !=
                VerificationStatus.pending
        ? VerificationStatus.fromCode(metaVerification)
        : userType.requiresVerification
        ? VerificationStatus.pending
        : VerificationStatus.approved;
    return UserModel(
      id: supabaseUser.id,
      email: supabaseUser.email ?? '',
      fullName: supabaseUser.userMetadata?['full_name'] as String? ?? 'User',
      phone: supabaseUser.phone,
      avatarUrl: supabaseUser.userMetadata?['avatar_url'] as String?,
      role: userType.code,
      userType: userType,
      verificationStatus: verificationStatus,
      createdAt: DateTime.now(),
    );
  }
}
