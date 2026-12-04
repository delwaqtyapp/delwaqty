import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/router/auth_redirect.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';

void main() {
  User mockUser({String role = 'customer'}) => User(
    id: 'user-123',
    email: 'test@example.com',
    fullName: 'Test User',
    role: role,
    createdAt: DateTime(2024),
  );

  const unlocked = DeviceLockState(unlocked: false, hasDeviceAccount: false);
  const locked = DeviceLockState(unlocked: false, hasDeviceAccount: true);

  String? redirect({
    required AuthState authState,
    required String location,
    bool recoveryPending = false,
    DeviceLockState deviceLock = unlocked,
    bool isWeb = true,
    String postAuthRoute = '/home',
  }) => resolveAuthRedirect(
    authState: authState,
    location: location,
    recoveryPending: recoveryPending,
    deviceLock: deviceLock,
    isWeb: isWeb,
    postAuthRoute: postAuthRoute,
  );

  group('isAuthRestoreSettled', () {
    test('initial, loading and error have not settled', () {
      expect(isAuthRestoreSettled(const AuthState.initial()), isFalse);
      expect(isAuthRestoreSettled(const AuthState.loading()), isFalse);
      expect(
        isAuthRestoreSettled(const AuthState.error(message: 'x')),
        isFalse,
      );
    });

    test('authenticated, guest and unauthenticated have settled', () {
      expect(
        isAuthRestoreSettled(AuthState.authenticated(user: mockUser())),
        isTrue,
      );
      expect(isAuthRestoreSettled(const AuthState.guest()), isTrue);
      expect(isAuthRestoreSettled(const AuthState.unauthenticated()), isTrue);
    });

    test('verification states have settled', () {
      expect(
        isAuthRestoreSettled(const AuthState.pendingVerification()),
        isTrue,
      );
      expect(
        isAuthRestoreSettled(
          const AuthState.emailConfirmationRequired(email: 'a@b.c'),
        ),
        isTrue,
      );
      expect(
        isAuthRestoreSettled(
          const AuthState.phoneVerificationRequired(phone: '010'),
        ),
        isTrue,
      );
    });
  });

  group('resolveAuthRedirect — undecided auth decides nothing (T3/T4)', () {
    test('initial on a merchant deep link stays put (was /welcome)', () {
      expect(
        redirect(
          authState: const AuthState.initial(),
          location: '/market/merchant/abc',
        ),
        isNull,
      );
    });

    test('loading on a merchant page stays put (was /welcome)', () {
      expect(
        redirect(
          authState: const AuthState.loading(),
          location: '/market/merchant/abc',
        ),
        isNull,
      );
    });

    test('loading on /home stays put — no mid-session yank to /welcome', () {
      expect(
        redirect(authState: const AuthState.loading(), location: '/home'),
        isNull,
      );
    });

    test('error on /login stays put so the failure stays visible', () {
      expect(
        redirect(
          authState: const AuthState.error(message: 'wrong password'),
          location: '/login',
        ),
        isNull,
      );
    });

    test('splash and onboarding never redirect, whatever the state', () {
      expect(
        redirect(
          authState: const AuthState.unauthenticated(),
          location: '/splash',
        ),
        isNull,
      );
      expect(
        redirect(
          authState: const AuthState.unauthenticated(),
          location: '/onboarding',
        ),
        isNull,
      );
    });
  });

  group('resolveAuthRedirect — settled auth', () {
    test('unauthenticated on a content route goes to /welcome', () {
      expect(
        redirect(
          authState: const AuthState.unauthenticated(),
          location: '/market/merchant/abc',
        ),
        '/welcome',
      );
    });

    test('unauthenticated on an auth route stays put', () {
      expect(
        redirect(
          authState: const AuthState.unauthenticated(),
          location: '/login',
        ),
        isNull,
      );
    });

    test('authenticated on a merchant deep link stays put', () {
      expect(
        redirect(
          authState: AuthState.authenticated(user: mockUser()),
          location: '/market/merchant/abc',
        ),
        isNull,
      );
    });

    test('authenticated on /login goes to the post-auth route', () {
      expect(
        redirect(
          authState: AuthState.authenticated(user: mockUser()),
          location: '/login',
        ),
        '/home',
      );
    });

    test('authenticated on /welcome goes to the post-auth route', () {
      expect(
        redirect(
          authState: AuthState.authenticated(user: mockUser()),
          location: '/welcome',
        ),
        '/home',
      );
    });

    test('guest on a restricted route goes to /login', () {
      expect(
        redirect(
          authState: const AuthState.guest(),
          location: '/market/checkout',
        ),
        '/login',
      );
    });

    test('guest on a merchant page stays put', () {
      expect(
        redirect(
          authState: const AuthState.guest(),
          location: '/market/merchant/abc',
        ),
        isNull,
      );
    });

    test('non-admin on an admin route goes to the post-auth route', () {
      expect(
        redirect(
          authState: AuthState.authenticated(user: mockUser()),
          location: '/admin',
        ),
        '/home',
      );
    });

    test('admin on an admin route stays put', () {
      expect(
        redirect(
          authState: AuthState.authenticated(user: mockUser(role: 'admin')),
          location: '/admin',
        ),
        isNull,
      );
    });

    test('pending verification goes to /pending-verification', () {
      expect(
        redirect(
          authState: const AuthState.pendingVerification(),
          location: '/home',
        ),
        '/pending-verification',
      );
      expect(
        redirect(
          authState: const AuthState.pendingVerification(),
          location: '/pending-verification',
        ),
        isNull,
      );
    });

    test('email confirmation required goes to /register', () {
      expect(
        redirect(
          authState: const AuthState.emailConfirmationRequired(
            email: 'a@b.c',
          ),
          location: '/home',
        ),
        '/register',
      );
    });
  });

  group('resolveAuthRedirect — recovery and device lock keep priority', () {
    test('recovery pending holds the member on /reset-password', () {
      expect(
        redirect(
          authState: const AuthState.initial(),
          location: '/reset-password',
          recoveryPending: true,
        ),
        isNull,
      );
      expect(
        redirect(
          authState: const AuthState.initial(),
          location: '/home',
          recoveryPending: true,
        ),
        '/reset-password',
      );
    });

    test('locked device (non-web) goes to /device-unlock even undecided', () {
      expect(
        redirect(
          authState: const AuthState.initial(),
          location: '/home',
          deviceLock: locked,
          isWeb: false,
        ),
        '/device-unlock',
      );
    });

    test('device lock does not apply on web', () {
      expect(
        redirect(
          authState: const AuthState.initial(),
          location: '/home',
          deviceLock: locked,
          isWeb: true,
        ),
        isNull,
      );
    });
  });

  group('resolveInitialLocation', () {
    test('no launch path plays the intro', () {
      expect(resolveInitialLocation(launchPath: null), '/splash');
      expect(resolveInitialLocation(launchPath: ''), '/splash');
    });

    test('a merchant deep link boots directly on it', () {
      expect(
        resolveInitialLocation(launchPath: '/market/merchant/abc'),
        '/market/merchant/abc',
      );
    });

    test('a product deep link boots directly on it', () {
      expect(
        resolveInitialLocation(launchPath: '/market/merchant/abc/product/def'),
        '/market/merchant/abc/product/def',
      );
    });

    test('a launch screen boots the intro, not the screen', () {
      for (final launch in [
        '/',
        '/splash',
        '/welcome',
        '/login',
        '/register',
        '/forgot-password',
        '/terms',
        '/pending-verification',
        '/device-unlock',
        '/reset-password',
      ]) {
        expect(
          resolveInitialLocation(launchPath: launch),
          '/splash',
          reason: launch,
        );
      }
    });

    test('a query string is stripped', () {
      expect(
        resolveInitialLocation(launchPath: '/market/merchant/abc?x=1'),
        '/market/merchant/abc',
      );
    });

    test('a relative path is not trusted', () {
      expect(
        resolveInitialLocation(launchPath: 'market/merchant/abc'),
        '/splash',
      );
    });
  });

  group('readLaunchPath', () {
    test('returns null off-web', () {
      expect(readLaunchPath(), isNull);
    });
  });
}
