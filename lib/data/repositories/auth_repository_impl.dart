import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/utils/public_config.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/domain/enums/verification_status.dart';
import 'package:delwaqty/domain/repositories/auth_repository.dart';
import 'package:delwaqty/data/datasources/remote/supabase_auth_data_source.dart';
import 'package:delwaqty/data/datasources/remote/supabase_profile_data_source.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:delwaqty/data/local/pending_signup_store.dart';
import 'package:delwaqty/data/models/user_model.dart';
import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/services/logger/app_logger.dart';

final authRepositoryImplProvider = Provider<AuthRepositoryImpl>((ref) {
  return AuthRepositoryImpl(
    ref.watch(supabaseAuthDataSourceProvider),
    ref.watch(supabaseProfileDataSourceProvider),
    ref.watch(loggerProvider),
  );
});

class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl(
    this._dataSource,
    this._profileDataSource,
    this._logger, {
    PendingSignupStore? pendingStore,
  }) : _pending = pendingStore ?? PendingSignupStore() {
    unawaited(_pending.purgeExpired());
  }

  final PendingSignupStore _pending;
  final Set<String> _flushing = {};

  final SupabaseAuthDataSource _dataSource;
  final SupabaseProfileDataSource _profileDataSource;
  final AppLogger _logger;

  @override
  Future<AuthResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _dataSource.signInWithEmail(
        email: email,
        password: password,
      );
      unawaited(
        flushPendingSignup(response.user?.id, response.user?.email ?? email),
      );
      return _mapAuthResponse(response);
    } on sb.AuthException catch (e) {
      _logger.e('Auth sign in error', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    } catch (e) {
      _logger.e('Unexpected sign in error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<AuthResult> signInWithIdentifier({
    required String identifier,
    required String password,
  }) async {
    try {
      final response = await _dataSource.signInWithIdentifier(
        identifier: identifier,
        password: password,
      );
      unawaited(flushPendingSignup(response.user?.id, response.user?.email));
      return _mapAuthResponse(response);
    } on sb.AuthException catch (e) {
      _logger.e('Identifier sign in error', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    } catch (e) {
      _logger.e('Unexpected identifier sign in error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<AuthResult> signUpWithEmail({
    required String email,
    required String password,
    String? fullName,
    String? phone,
    String? phoneVerificationChallenge,
    String? contactPhone,
    UserType userType = UserType.customer,
    String language = 'en',
    Uint8List? idCardBytes,
    String? idCardFileName,
    Uint8List? profilePhotoBytes,
    String? profilePhotoFileName,
    Uint8List? tradeLicenseBytes,
    String? tradeLicenseFileName,
    Uint8List? drivingLicenseBytes,
    String? drivingLicenseFileName,
  }) async {
    try {
      final response = await _dataSource.signUpWithEmail(
        email: email,
        password: password,
        fullName: fullName,
        phone: phone,
        phoneVerificationChallenge: phoneVerificationChallenge,
        contactPhone: contactPhone,
        userType: userType.code,
        language: language,
      );
      if (response.session != null && response.user != null) {
        await _persistSignUpProfile(
          userId: response.user!.id,
          email: email,
          fullName: fullName,
          phone: phone,
          userType: userType,
          language: language,
          idCardBytes: idCardBytes,
          idCardFileName: idCardFileName,
          profilePhotoBytes: profilePhotoBytes,
          profilePhotoFileName: profilePhotoFileName,
          tradeLicenseBytes: tradeLicenseBytes,
          tradeLicenseFileName: tradeLicenseFileName,
          drivingLicenseBytes: drivingLicenseBytes,
          drivingLicenseFileName: drivingLicenseFileName,
        );
      } else if (response.user != null &&
          (response.user!.identities?.isNotEmpty ?? false)) {
        // A brand-new identity only: for an email that already has an account
        // the server answers with a user that has no identities, and nothing
        // from this form may be kept or applied to that account.
        // Email confirmation is on: there is no session yet, so storage and
        // profile writes would be refused. Keep the picked files on this
        // device and upload them after the first signed-in session.
        final files = <String, ({String name, Uint8List bytes})>{
          if (idCardBytes != null && idCardFileName != null)
            'id_card': (name: idCardFileName, bytes: idCardBytes),
          if (profilePhotoBytes != null && profilePhotoFileName != null)
            'profile_photo': (
              name: profilePhotoFileName,
              bytes: profilePhotoBytes,
            ),
          if (tradeLicenseBytes != null && tradeLicenseFileName != null)
            'trade_license': (
              name: tradeLicenseFileName,
              bytes: tradeLicenseBytes,
            ),
          if (drivingLicenseBytes != null && drivingLicenseFileName != null)
            'driving_license': (
              name: drivingLicenseFileName,
              bytes: drivingLicenseBytes,
            ),
        };
        if (files.isNotEmpty) {
          await _pending.save(
            PendingSignup(
              email: email,
              userId: response.user!.id,
              userType: userType.code,
              language: language,
              fullName: fullName,
              phone: phone,
              files: files,
            ),
          );
        }
      }
      return _mapAuthResponse(response);
    } on sb.AuthException catch (e) {
      _logger.e('Auth sign up error', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    } catch (e) {
      _logger.e('Unexpected sign up error', e);
      throw ServerException(message: e.toString());
    }
  }

  /// Uploads files kept by [signUpWithEmail] when there was no session. Runs
  /// after a signed-in session for the same auth user. Silent: on failure the
  /// files stay for the next sign-in (wiped after a few failed attempts or 7
  /// days). It only fills the document and photo columns of the user's own
  /// row; it never writes role, user type or verification status, and an
  /// "already exists" answer from storage counts as uploaded.
  @visibleForTesting
  Future<void> flushPendingSignup(String? userId, String? email) async {
    if (userId == null || email == null || email.isEmpty) return;
    final key = email.trim().toLowerCase();
    if (!_flushing.add(key)) return;
    try {
      final p = await _pending.load(email);
      if (p == null) return;
      if (p.userId != userId) return;
      // Bind the record to this signup attempt: the user row must have been
      // created when the record was saved. Otherwise it belongs to some older
      // account, so discard it and never upload into that account's folder.
      final row = await _profileDataSource.getProfile(userId);
      final saved = p.createdAtMs;
      if (saved == null ||
          (row.createdAt.millisecondsSinceEpoch - saved).abs() >
              const Duration(minutes: 15).inMilliseconds) {
        await _pending.clear(email);
        return;
      }
      final urls = <String, String>{};
      Future<void> up(String slot, String folder, String column) async {
        final f = p.files[slot];
        if (f == null) return;
        urls[column] = await _profileDataSource.uploadFile(
          userId: userId,
          folder: folder,
          bytes: f.bytes,
          fileName: f.name,
          allowExisting: true,
        );
      }

      await up('id_card', 'id_cards', 'id_card_url');
      await up('profile_photo', 'profile_photos', 'profile_photo_url');
      await up('trade_license', 'trade_licenses', 'trade_license_url');
      await up('driving_license', 'driving_licenses', 'driving_license_url');
      if (urls.isNotEmpty) {
        await _profileDataSource.updateProfile(userId: userId, data: urls);
      }
      await _pending.clear(email);
    } catch (e) {
      _logger.e('Pending signup upload failed; will retry at next sign in', e);
      await _pending.recordFailure(email);
    } finally {
      _flushing.remove(key);
    }
  }

  Future<void> _persistSignUpProfile({
    required String userId,
    required String email,
    String? fullName,
    String? phone,
    required UserType userType,
    String language = 'en',
    Uint8List? idCardBytes,
    String? idCardFileName,
    Uint8List? profilePhotoBytes,
    String? profilePhotoFileName,
    Uint8List? tradeLicenseBytes,
    String? tradeLicenseFileName,
    Uint8List? drivingLicenseBytes,
    String? drivingLicenseFileName,
  }) async {
    String? idCardUrl;
    String? profilePhotoUrl;
    String? tradeLicenseUrl;
    String? drivingLicenseUrl;

    if (idCardBytes != null && idCardFileName != null) {
      idCardUrl = await _profileDataSource.uploadFile(
        userId: userId,
        folder: 'id_cards',
        bytes: idCardBytes,
        fileName: idCardFileName,
      );
    }
    if (profilePhotoBytes != null && profilePhotoFileName != null) {
      profilePhotoUrl = await _profileDataSource.uploadFile(
        userId: userId,
        folder: 'profile_photos',
        bytes: profilePhotoBytes,
        fileName: profilePhotoFileName,
      );
    }
    if (tradeLicenseBytes != null && tradeLicenseFileName != null) {
      tradeLicenseUrl = await _profileDataSource.uploadFile(
        userId: userId,
        folder: 'trade_licenses',
        bytes: tradeLicenseBytes,
        fileName: tradeLicenseFileName,
      );
    }
    if (drivingLicenseBytes != null && drivingLicenseFileName != null) {
      drivingLicenseUrl = await _profileDataSource.uploadFile(
        userId: userId,
        folder: 'driving_licenses',
        bytes: drivingLicenseBytes,
        fileName: drivingLicenseFileName,
      );
    }

    var verificationStatus = userType.requiresVerification
        ? VerificationStatus.pending
        : VerificationStatus.approved;
    if (userType == UserType.merchant || userType == UserType.provider) {
      var requireDocs = false;
      final raw = await readPublicConfigValue(
        sb.Supabase.instance.client,
        'require_provider_documents',
      );
      requireDocs = (raw as bool?) ?? false;
      if (!requireDocs) {
        verificationStatus = VerificationStatus.approved;
      }
    }

    final model = UserModel(
      id: userId,
      email: email,
      fullName: fullName,
      phone: phone != null && phone.trim().isNotEmpty ? phone.trim() : null,
      language: language,
      role: userType.code,
      userType: userType,
      verificationStatus: verificationStatus,
      idCardUrl: idCardUrl,
      profilePhotoUrl: profilePhotoUrl,
      tradeLicenseUrl: tradeLicenseUrl,
      drivingLicenseUrl: drivingLicenseUrl,
      createdAt: DateTime.now(),
    );
    await _profileDataSource.upsertProfile(model);
  }

  @override
  Future<void> signInWithPhone({required String phone}) async {
    try {
      await _dataSource.signInWithPhone(phone: phone);
    } on sb.AuthException catch (e) {
      _logger.e('Phone sign in error', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    } catch (e) {
      _logger.e('Unexpected phone sign in error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<AuthResult> verifyOTP({
    required String phone,
    required String otp,
  }) async {
    try {
      final response = await _dataSource.verifyOTP(phone: phone, otp: otp);
      return _mapAuthResponse(response);
    } on sb.AuthException catch (e) {
      _logger.e('OTP verification error', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    } catch (e) {
      _logger.e('Unexpected OTP verification error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<AuthResult> signInWithGoogle() async {
    try {
      final initiated = await _dataSource.signInWithGoogle();
      if (!initiated) {
        throw const AuthException(message: 'Google sign in was cancelled');
      }
      final session = _dataSource.currentSession;
      final user = _dataSource.currentSupabaseUser;
      if (session != null && user != null) {
        return _mapSessionToResult(session, user);
      }
      return const AuthResult(userId: '');
    } on sb.AuthException catch (e) {
      _logger.e('Google sign in error', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    } catch (e) {
      _logger.e('Unexpected Google sign in error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<AuthResult> signInWithApple() async {
    try {
      final initiated = await _dataSource.signInWithApple();
      if (!initiated) {
        throw const AuthException(message: 'Apple sign in was cancelled');
      }
      final session = _dataSource.currentSession;
      final user = _dataSource.currentSupabaseUser;
      if (session != null && user != null) {
        return _mapSessionToResult(session, user);
      }
      return const AuthResult(userId: '');
    } on sb.AuthException catch (e) {
      _logger.e('Apple sign in error', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    } catch (e) {
      _logger.e('Unexpected Apple sign in error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<AuthResult> signInWithFacebook() async {
    try {
      final initiated = await _dataSource.signInWithFacebook();
      if (!initiated) {
        throw const AuthException(message: 'Facebook sign in was cancelled');
      }
      final session = _dataSource.currentSession;
      final user = _dataSource.currentSupabaseUser;
      if (session != null && user != null) {
        return _mapSessionToResult(session, user);
      }
      return const AuthResult(userId: '');
    } on sb.AuthException catch (e) {
      _logger.e('Facebook sign in error', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    } catch (e) {
      _logger.e('Unexpected Facebook sign in error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _dataSource.signOut();
      unawaited(_pending.clearAll());
    } catch (e) {
      _logger.e('Sign out error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<void> resetPassword({required String email}) async {
    try {
      await _dataSource.resetPassword(email);
    } catch (e) {
      _logger.e('Reset password error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<void> resendEmailConfirmation({required String email}) async {
    try {
      await _dataSource.resendEmailConfirmation(email: email);
    } catch (e) {
      _logger.e('Resend confirmation email error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<void> deleteAccount() async {
    try {
      await _dataSource.deleteAccount();
    } catch (e) {
      _logger.e('Delete account error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<void> updateBiometricEnabled({
    required String userId,
    required bool enabled,
  }) async {
    try {
      await _profileDataSource.updateProfile(
        userId: userId,
        data: {'is_biometric_enabled': enabled},
      );
    } catch (e) {
      _logger.e('Update biometric flag error', e);
      throw ServerException(message: e.toString());
    }
  }

  @override
  Future<AuthResult?> getCurrentSession() async {
    final session = _dataSource.currentSession;
    if (session == null) return null;
    final user = _dataSource.currentSupabaseUser;
    if (user == null) return null;
    return _mapSessionToResult(session, user);
  }

  @override
  Future<void> refreshSession() async {
    try {
      await _dataSource.refreshSession();
    } on sb.AuthException catch (e) {
      _logger.e('Session refresh failed', e);
      throw AuthException(
        message: e.message,
        statusCode: int.tryParse(e.statusCode ?? ''),
      );
    }
  }

  @override
  Stream<AuthEvent> get onAuthStateChange {
    return _dataSource.authStateChanges.map((state) {
      final event = state.event;
      final session = state.session;
      final user = session?.user;
      if (event == sb.AuthChangeEvent.signedIn && user != null) {
        // The confirmation link signs the user in without going through
        // signInWith*: upload any files kept at registration.
        unawaited(flushPendingSignup(user.id, user.email));
      }
      return AuthEvent(
        type: _mapEventType(event),
        userId: user?.id,
        email: user?.email,
        provider: _mapProvider(user),
      );
    });
  }

  AuthResult _mapAuthResponse(sb.AuthResponse response) {
    final user = response.user;
    if (user == null) {
      throw const AuthException(message: 'Authentication failed: no user');
    }
    return AuthResult(
      userId: user.id,
      email: user.email,
      phone: user.phone,
      fullName: user.userMetadata?['full_name'] as String?,
      avatarUrl: user.userMetadata?['avatar_url'] as String?,
      provider: _mapProvider(user),
      accessToken: response.session?.accessToken,
      refreshToken: response.session?.refreshToken,
      isNewUser: response.session != null,
    );
  }

  AuthResult _mapSessionToResult(sb.Session session, sb.User user) {
    return AuthResult(
      userId: user.id,
      email: user.email,
      phone: user.phone,
      fullName: user.userMetadata?['full_name'] as String?,
      avatarUrl: user.userMetadata?['avatar_url'] as String?,
      provider: _mapProvider(user),
      accessToken: session.accessToken,
      refreshToken: session.refreshToken,
    );
  }

  AuthEventType _mapEventType(sb.AuthChangeEvent event) {
    return switch (event) {
      sb.AuthChangeEvent.signedIn => AuthEventType.signedIn,
      sb.AuthChangeEvent.signedOut => AuthEventType.signedOut,
      sb.AuthChangeEvent.tokenRefreshed => AuthEventType.tokenRefreshed,
      sb.AuthChangeEvent.passwordRecovery => AuthEventType.passwordRecovery,
      sb.AuthChangeEvent.userUpdated => AuthEventType.signedIn,
      sb.AuthChangeEvent.mfaChallengeVerified => AuthEventType.mfaChallenge,
      _ => AuthEventType.signedIn,
    };
  }

  AuthProviderType _mapProvider(sb.User? user) {
    if (user == null) return AuthProviderType.email;
    final appMetadata = user.appMetadata;
    final provider = appMetadata['provider'] as String?;
    return switch (provider) {
      'google' => AuthProviderType.google,
      'apple' => AuthProviderType.apple,
      'facebook' => AuthProviderType.facebook,
      'phone' => AuthProviderType.phone,
      'email' => AuthProviderType.email,
      _ =>
        user.email != null
            ? AuthProviderType.email
            : AuthProviderType.anonymous,
    };
  }
}
