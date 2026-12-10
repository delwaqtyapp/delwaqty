import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, AuthRetryableFetchException, SignOutScope, Supabase;
import 'package:delwaqty/core/utils/public_config.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/services/supabase/logout_guard_client.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/domain/repositories/auth_repository.dart';
import 'package:delwaqty/domain/usecases/auth/auth_usecases.dart';
import 'package:delwaqty/domain/usecases/user/get_user.dart';
import 'package:delwaqty/core/errors/error_handler.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/services/push_notification/push_notification_service.dart';

final requireProviderDocumentsProvider = FutureProvider<bool>((ref) async {
  final raw = await readPublicConfigValue(
    Supabase.instance.client,
    'require_provider_documents',
  );
  return (raw as bool?) ?? false;
});

/// Which signup/login buttons the server currently offers
/// (platform_settings.feature_flags.auth_methods). An unreadable reply
/// (non-Map, or `email` not a boolean) throws [AuthMethodsInvalidPayload]
/// instead of defaulting, so callers can tell "unknown" from "closed" and
/// offer a retry; a failed lookup surfaces as an error for the same reason.
class AuthMethods {
  const AuthMethods({
    this.email = false,
    this.facebook = false,
    this.google = true,
  });
  final bool email;
  final bool facebook;
  final bool google;
}

/// The raw `auth_methods` call. It sits behind a provider so a test can drive a
/// hanging or failing lookup while the provider's own rules - the per-attempt
/// deadline, the payload check, the retry cap - are the ones that run.
final authMethodsRpcProvider = Provider<Future<dynamic> Function()>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return () => client.rpc('auth_methods');
});

final authMethodsProvider = FutureProvider<AuthMethods>(
  (ref) async => fetchAuthMethods(ref.watch(authMethodsRpcProvider)),
  // Riverpod's default retry is 10 attempts with backoff up to 6.4s
  // (38.2s of waiting before the user sees anything). This lookup is the
  // register screen: cap it at 2 automatic retries (300ms, then 600ms),
  // so a fast failure reaches the retry card in under a second and a
  // hanging attempt can never hold the screen longer than 3 x 6s + 0.9s.
  retry: authMethodsRetry,
);

/// Automatic retries for [authMethodsProvider]: one more attempt, then stop and
/// let the retry card take over. Returning null ends retrying (Riverpod
/// `ProviderContainer.defaultRetry` in riverpod 3.4.3).
///
/// One retry is deliberate: two attempts at six seconds each plus the 300ms
/// pause is about 12.3s before the customer sees the card, and a tap is a
/// better third try than a spinner he cannot act on.
Duration? authMethodsRetry(int retryCount, Object error) {
  if (retryCount >= 1) return null;
  return const Duration(milliseconds: 300);
}

/// One attempt at the `auth_methods` lookup, bounded end to end.
///
/// [rpc] is the raw call so tests can drive a hanging or failing lookup
/// without Supabase. A reply that never arrives throws [TimeoutException]
/// after [timeout] instead of leaving the register page on a spinner.
Future<AuthMethods> fetchAuthMethods(
  Future<dynamic> Function() rpc, {
  Duration timeout = const Duration(seconds: 6),
}) async {
  final r = await rpc().timeout(timeout);
  return parseAuthMethodsResponse(r);
}

/// Thrown when the `auth_methods` reply cannot be read as feature flags.
/// The lookup outcome is unknown in that case, never "closed".
class AuthMethodsInvalidPayload implements Exception {
  const AuthMethodsInvalidPayload(this.receivedType);

  /// Runtime type of the reply that failed to parse (a type name, never
  /// user data).
  final String receivedType;

  @override
  String toString() => 'AuthMethodsInvalidPayload(received: $receivedType)';
}

/// Reads the `auth_methods` reply as feature flags.
///
/// The `email` flag is what decides "closed" vs "open", so it must be a
/// real boolean: a missing or mistyped `email` is an unreadable reply
/// (unknown), not a closed sign-up. The other flags keep their lenient
/// defaults (Google on, Facebook off) because they never close sign-up.
AuthMethods parseAuthMethodsResponse(dynamic r) {
  if (r is! Map || r['email'] is! bool) {
    throw AuthMethodsInvalidPayload(r.runtimeType.toString());
  }
  return AuthMethods(
    email: r['email'] == true,
    facebook: r['facebook'] == true,
    google: r['google'] != false,
  );
}

final authStateProvider = NotifierProvider<AuthStateNotifier, AuthState>(
  AuthStateNotifier.new,
);

/// Result of signing in with a saved account's token.
enum SavedSignIn { ok, rejected, network }

class AuthStateNotifier extends Notifier<AuthState> {
  StreamSubscription? _authSubscription;
  bool _isSignUpInProgress = false;
  bool _isSignInInProgress = false;
  bool _cachedRequireProviderDocuments = false;

  @override
  AuthState build() {
    ref.onDispose(() {
      _authSubscription?.cancel();
    });
    return const AuthState.initial();
  }

  SignUpUseCase get _signUpUseCase => ref.read(signUpUseCaseProvider);
  SignInWithPhoneUseCase get _signInWithPhoneUseCase =>
      ref.read(signInWithPhoneUseCaseProvider);
  VerifyOTPUseCase get _verifyOTPUseCase => ref.read(verifyOTPUseCaseProvider);
  SignOutUseCase get _signOutUseCase => ref.read(signOutUseCaseProvider);
  ResetPasswordUseCase get _resetPasswordUseCase =>
      ref.read(resetPasswordUseCaseProvider);
  DeleteAccountUseCase get _deleteAccountUseCase =>
      ref.read(deleteAccountUseCaseProvider);
  AppLogger get _logger => ref.read(loggerProvider);

  Future<void> _refreshRequireProviderDocuments() async {
    try {
      _cachedRequireProviderDocuments = await ref
          .read(requireProviderDocumentsProvider.future)
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      _cachedRequireProviderDocuments = false;
    }
  }

  void startAuthListener() {
    _authSubscription?.cancel();
    try {
      final authRepo = ref.read(authRepositoryProvider);
      _authSubscription = authRepo.onAuthStateChange.listen((event) {
        _logger.i('Auth event: ${event.type}');
        switch (event.type) {
          case AuthEventType.signedIn:
            unawaited(_rotateSavedToken());
            ref.read(pushNotificationServiceProvider).initialize();
            if (!_isSignUpInProgress && !_isSignInInProgress) {
              checkAuthStatus();
            }
          case AuthEventType.signedOut:
            _isSignUpInProgress = false;
            state = const AuthState.unauthenticated();
          case AuthEventType.tokenRefreshed:
            unawaited(_rotateSavedToken());
            _logger.i('Token refreshed');
          case AuthEventType.passwordRecovery:
            _logger.i('Password recovery');
          case AuthEventType.mfaChallenge:
            _logger.i('MFA challenge');
        }
      });
    } catch (e) {
      _logger.e('Auth listener start failed', e);
    }
  }

  /// Silent re-save of the rotated refresh token of a saved account (public
  /// key encryption, no fingerprint prompt). No-op for unsaved accounts.
  Future<void> _rotateSavedToken() async {
    try {
      final svc = ref.read(savedSessionServiceProvider);
      final id = svc.currentUserId;
      final token = svc.currentRefreshToken;
      if (id == null || token == null) return;
      await ref.read(savedSessionStoreProvider).rotate(id, token);
    } catch (_) {}
  }

  /// Signs in with a saved account's token (after the fingerprint). On a
  /// rejected token the account is marked "needs sign-in" and nothing retries.
  Future<SavedSignIn> signInWithSavedSession({
    required String userId,
    required String refreshToken,
  }) async {
    _isSignInInProgress = true;
    state = const AuthState.loading();
    var adopted = false;
    try {
      await ref.read(savedSessionServiceProvider).adopt(refreshToken);
      adopted = true;
      // Re-save the rotated token first, before any other work, so a crash
      // right after adopt cannot leave the saved copy behind the server.
      final svc = ref.read(savedSessionServiceProvider);
      final rotated = svc.currentRefreshToken;
      if (rotated != null) {
        await ref.read(savedSessionStoreProvider).rotate(userId, rotated);
      }
      await _refreshRequireProviderDocuments();
      final user = await ref
          .read(getCurrentUserUseCaseProvider)
          .call()
          .timeout(const Duration(seconds: 12));
      state = _resolveAuthenticated(user);
      return SavedSignIn.ok;
    } catch (e) {
      _logger.e('Saved session sign in failed ${e.runtimeType}');
      // Only the server refusing the token marks it rejected. A timeout,
      // offline state or 5xx keeps the saved token so the user can retry.
      // Only the server refusing the token marks it rejected (see
      // isSavedTokenRejection); a timeout, offline state or 5xx keeps it.
      final rejected = !adopted && isSavedTokenRejection(e);
      if (rejected) {
        await ref.read(savedSessionStoreProvider).markRejected(userId);
      }
      if (adopted) {
        // The client holds a live session but the profile did not load: end
        // it on this phone only (the saved token and the server session stay).
        LogoutGuardClient.keepServerSession = true;
        try {
          await Supabase.instance.client.auth.signOut(
            scope: SignOutScope.local,
          );
        } catch (_) {
        } finally {
          LogoutGuardClient.keepServerSession = false;
        }
      }
      state = const AuthState.unauthenticated();
      return rejected ? SavedSignIn.rejected : SavedSignIn.network;
    } finally {
      _isSignInInProgress = false;
    }
  }

  void stopAuthListener() {
    _authSubscription?.cancel();
    _authSubscription = null;
  }

  Future<void> checkAuthStatus() async {
    state = const AuthState.loading();
    try {
      final authRepo = ref.read(authRepositoryProvider);
      var session = await authRepo.getCurrentSession();
      // Persisted session exists but its access token expired (e.g. cold
      // start after 1h): refresh it before deciding the auth state so the
      // customer stays logged in permanently instead of being signed out.
      if (session == null) {
        try {
          await authRepo.refreshSession();
          session = await authRepo.getCurrentSession();
        } catch (_) {}
      }
      if (session != null) {
        await _refreshRequireProviderDocuments();
        final user = await ref
            .read(getCurrentUserUseCaseProvider)
            .call()
            .timeout(const Duration(seconds: 12));
        state = _resolveAuthenticated(user);
      } else {
        state = const AuthState.unauthenticated();
      }
    } catch (e) {
      _logger.e('Auth check failed', e);
      state = const AuthState.unauthenticated();
    }
  }

  /// Signs in with an email, phone number, OR a username through the
  /// auth-login-identifier edge function: the identifier and password go
  /// to the server, which resolves the account. No email is disclosed
  /// before authentication; the adopted SDK session then holds the
  /// normal authenticated session data.
  Future<void> signIn({required String email, required String password}) async {
    _isSignInInProgress = true;
    state = const AuthState.loading();
    try {
      await ref.read(signInWithIdentifierUseCaseProvider)(
        identifier: email.trim(),
        password: password,
      );
      await _refreshRequireProviderDocuments();
      // Bound the profile fetch so a slow/hanging network after sign-in (e.g.
      // right after a logout) can never leave the app stuck on "loading".
      final user = await ref
          .read(getCurrentUserUseCaseProvider)
          .call()
          .timeout(const Duration(seconds: 12));
      state = _resolveAuthenticated(user);
    } catch (e) {
      _logger.e('Sign in failed', e);
      final failure = handleException(e);
      state = AuthState.error(message: failure.message);
    } finally {
      _isSignInInProgress = false;
    }
  }

  /// Launches the Google OAuth flow in the system browser. The session
  /// arrives through the `io.delwaqty://login-callback` deep link; the auth
  /// listener then moves the state to authenticated.
  Future<void> signInWithGoogle() async {
    await _signInWithOAuth(() => ref.read(signInWithGoogleUseCaseProvider)());
  }

  /// Launches the Facebook OAuth flow; same deep-link return as Google.
  Future<void> signInWithFacebook() async {
    await _signInWithOAuth(() => ref.read(signInWithFacebookUseCaseProvider)());
  }

  Future<void> _signInWithOAuth(Future<void> Function() launch) async {
    try {
      await launch();
    } catch (e) {
      _logger.e('OAuth sign in failed', e);
      final failure = handleException(e);
      state = AuthState.error(message: failure.message);
    }
  }

  Future<void> signUp({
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
    _isSignUpInProgress = true;
    state = const AuthState.loading();
    try {
      final result = await _signUpUseCase(
        email: email,
        password: password,
        fullName: fullName,
        phone: phone,
        phoneVerificationChallenge: phoneVerificationChallenge,
        contactPhone: contactPhone,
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
      if (result.accessToken == null) {
        state = AuthState.emailConfirmationRequired(email: email);
        _isSignUpInProgress = false;
        return;
      }
      await _refreshRequireProviderDocuments();
      final user = await ref.read(getCurrentUserUseCaseProvider).call();
      state = _resolveAuthenticated(user);
    } catch (e) {
      _logger.e('Sign up failed', e);
      final failure = handleException(e);
      state = AuthState.error(message: failure.message);
    } finally {
      _isSignUpInProgress = false;
    }
  }

  Future<void> signInWithPhone({required String phone}) async {
    state = const AuthState.loading();
    try {
      await _signInWithPhoneUseCase(phone: phone);
      state = AuthState.phoneVerificationRequired(phone: phone);
    } catch (e) {
      _logger.e('Phone sign in failed', e);
      final failure = handleException(e);
      state = AuthState.error(message: failure.message);
    }
  }

  Future<void> verifyOTP({required String phone, required String otp}) async {
    state = const AuthState.loading();
    try {
      await _verifyOTPUseCase(phone: phone, otp: otp);
      await _refreshRequireProviderDocuments();
      final user = await ref.read(getCurrentUserUseCaseProvider).call();
      state = _resolveAuthenticated(user);
    } catch (e) {
      _logger.e('OTP verification failed', e);
      final failure = handleException(e);
      state = AuthState.error(message: failure.message);
    }
  }

  /// Resends the signup confirmation email through GoTrue (works for any
  /// account still in the unconfirmed state, e.g. after a missed activation
  /// link). Re-throws so callers can surface the outcome in the UI.
  Future<void> resendEmailConfirmation({required String email}) async {
    try {
      await ref.read(resendEmailConfirmationUseCaseProvider).call(email: email);
    } catch (e, stack) {
      _logger.e('Resend confirmation failed', e, stack);
      rethrow;
    }
  }

  Future<void> signOut() async {
    state = const AuthState.loading();
    try {
      try {
        final pushService = ref.read(pushNotificationServiceProvider);
        await pushService.deactivateTokensOnLogout();
      } catch (_) {}
      // A saved account stays signed in on the server so the
      // fingerprint login keeps working; everything else revokes as before.
      var keep = false;
      try {
        final svc = ref.read(savedSessionServiceProvider);
        final id = svc.currentUserId;
        final token = svc.currentRefreshToken;
        final store = ref.read(savedSessionStoreProvider);
        if (id != null && token != null && await store.isSaved(id)) {
          await store.rotate(id, token);
          keep = true;
        }
      } catch (_) {}
      LogoutGuardClient.keepServerSession = keep;
      try {
        await _signOutUseCase();
      } finally {
        LogoutGuardClient.keepServerSession = false;
      }
      state = const AuthState.unauthenticated();
    } catch (e) {
      _logger.e('Sign out failed', e);
      final failure = handleException(e);
      state = AuthState.error(message: failure.message);
    }
  }

  Future<void> resetPassword({required String email}) async {
    try {
      await _resetPasswordUseCase(email: email);
    } catch (e) {
      _logger.e('Password reset failed', e);
      rethrow;
    }
  }

  Future<void> deleteAccount() async {
    final current = state;
    final userId = current.whenOrNull(authenticated: (user) => user.id);
    state = const AuthState.loading();
    try {
      await _deleteAccountUseCase();
      if (userId != null && userId.isNotEmpty) {
        try {
          await ref.read(biometricAuthStoreProvider).clearForUser(userId);
        } catch (_) {}
      }
      state = const AuthState.unauthenticated();
    } catch (e) {
      _logger.e('Account deletion failed', e);
      final failure = handleException(e);
      state = AuthState.error(message: failure.message);
    }
  }

  Future<void> updateBiometricEnabled({required bool enabled}) async {
    final current = state;
    if (current is! AuthAuthenticated) return;
    try {
      await ref
          .read(updateBiometricEnabledUseCaseProvider)
          .call(userId: current.user.id, enabled: enabled);
      final user = await ref.read(getCurrentUserUseCaseProvider).call();
      state = _resolveAuthenticated(user);
    } catch (e) {
      _logger.e('Failed to update biometric flag', e);
    }
  }

  Future<void> invalidateBiometricCredentials({required String userId}) async {
    try {
      await ref.read(biometricAuthStoreProvider).clearForUser(userId);
    } catch (_) {}
    final current = state;
    if (current is AuthAuthenticated && current.user.id == userId) {
      try {
        await updateBiometricEnabled(enabled: false);
      } catch (_) {}
    }
  }

  void enterGuestMode() {
    state = const AuthState.guest();
  }

  AuthState _resolveAuthenticated(User user) {
    final requireDocs =
        ref.read(requireProviderDocumentsProvider).asData?.value ??
        _cachedRequireProviderDocuments;
    final isMerchantOrProvider =
        user.userType == UserType.merchant ||
        user.userType == UserType.provider;
    if (isMerchantOrProvider && !requireDocs) {
      return AuthState.authenticated(user: user);
    }
    if (user.userType.requiresVerification &&
        !user.verificationStatus.isApproved) {
      return const AuthState.pendingVerification();
    }
    return AuthState.authenticated(user: user);
  }
}
