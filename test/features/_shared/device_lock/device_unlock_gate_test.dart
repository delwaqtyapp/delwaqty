import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:delwaqty/features/_shared/device_lock/presentation/device_unlock_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _locked = DeviceLockState(unlocked: false, hasDeviceAccount: true);
const _open = DeviceLockState(unlocked: false, hasDeviceAccount: false);

class _Store extends SavedSessionStore {
  @override
  Future<List<SavedLoginAccount>> accounts() async => const [
    SavedLoginAccount(userId: 'u1', label: 'ops@example.com'),
  ];
}

class _LockedNotifier extends DeviceLockNotifier {
  @override
  DeviceLockState build() => _locked;
}

/// signOut either clears the (test-held) session or fails and leaves it.
class _AuthNotifier extends AuthStateNotifier {
  _AuthNotifier(this.session, {required this.signOutWorks});
  final _Session session;
  final bool signOutWorks;

  @override
  AuthState build() => const AuthState.initial();

  void resolve(AuthState next) => state = next;

  @override
  Future<void> signOut() async {
    if (signOutWorks) {
      session.userId = null;
      state = const AuthState.unauthenticated();
    } else {
      state = const AuthState.error(message: 'offline');
    }
  }
}

class _Session {
  _Session(this.userId);
  String? userId;
}

void main() {
  group('deviceLockRedirect', () {
    test('locked: every location, auth routes included, goes to the lock', () {
      for (final loc in ['/login', '/register', '/forgot-password', '/admin']) {
        expect(
          deviceLockRedirect(isWeb: false, lock: _locked, location: loc),
          '/device-unlock',
          reason: loc,
        );
      }
    });

    test('locked: the unlock page itself stays', () {
      expect(
        deviceLockRedirect(
          isWeb: false,
          lock: _locked,
          location: '/device-unlock',
        ),
        isNull,
      );
    });

    test('not locked, unlocked, or web: gate does not apply', () {
      expect(
        deviceLockRedirect(isWeb: false, lock: _open, location: '/login'),
        isNull,
      );
      expect(
        deviceLockRedirect(
          isWeb: false,
          lock: _locked.copyWith(unlocked: true),
          location: '/login',
        ),
        isNull,
      );
      expect(
        deviceLockRedirect(isWeb: true, lock: _locked, location: '/login'),
        isNull,
      );
    });
  });

  testWidgets(
    'cold start: first redirect lands on /login before init, then the lock '
    'moves it to /device-unlock',
    (tester) async {
      final c = ProviderContainer(
        overrides: [
          appFlavorProvider.overrideWithValue(AppFlavor.admin),
          persistedSessionUserIdProvider.overrideWithValue('u1'),
          savedSessionStoreProvider.overrideWithValue(_Store()),
        ],
      );
      addTearDown(c.dispose);
      final refresh = ValueNotifier<int>(0);
      c.listen(deviceLockProvider, (_, _) => refresh.value++);
      final router = GoRouter(
        initialLocation: '/login',
        refreshListenable: refresh,
        redirect: (context, state) => deviceLockRedirect(
          isWeb: false,
          lock: c.read(deviceLockProvider),
          location: state.matchedLocation,
        ),
        routes: [
          GoRoute(path: '/login', builder: (_, _) => const Text('LOGIN')),
          GoRoute(
            path: '/device-unlock',
            builder: (_, _) => const Text('UNLOCK'),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      expect(find.text('LOGIN'), findsOneWidget);

      await c.read(deviceLockProvider.notifier).init();
      await tester.pumpAndSettle();
      expect(find.text('UNLOCK'), findsOneWidget);
      expect(find.text('LOGIN'), findsNothing);
    },
  );

  testWidgets(
    'recovery finishes while the lock is still on: ends on /device-unlock',
    (tester) async {
      var pending = true;
      final c = ProviderContainer(
        overrides: [deviceLockProvider.overrideWith(_LockedNotifier.new)],
      );
      addTearDown(c.dispose);
      DeviceLockState lock() => c.read(deviceLockProvider);
      final refresh = ValueNotifier<int>(0);
      // Same order as the real routers: recovery guard first, lock second.
      final router = GoRouter(
        initialLocation: resetPasswordRoute,
        refreshListenable: refresh,
        redirect: (context, state) {
          final loc = state.matchedLocation;
          if (pending || loc == resetPasswordRoute) {
            return recoveryRedirect(pending: pending, location: loc);
          }
          return deviceLockRedirect(isWeb: false, lock: lock(), location: loc);
        },
        routes: [
          GoRoute(
            path: resetPasswordRoute,
            builder: (_, _) => const Text('RESET'),
          ),
          GoRoute(path: '/login', builder: (_, _) => const Text('LOGIN')),
          GoRoute(
            path: '/device-unlock',
            builder: (_, _) => const Text('UNLOCK'),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(find.text('RESET'), findsOneWidget);
      // A pending recovery does not unlock the gate.
      expect(lock().isLocked, isTrue);

      pending = false;
      refresh.value++;
      await tester.pumpAndSettle();
      expect(find.text('UNLOCK'), findsOneWidget);
      expect(find.text('LOGIN'), findsNothing);
      expect(find.text('RESET'), findsNothing);
      expect(lock().isLocked, isTrue);

      // Once the member unlocks, the gate lets them through.
      c.read(deviceLockProvider.notifier).markUnlocked();
      router.go('/login');
      await tester.pumpAndSettle();
      expect(find.text('LOGIN'), findsOneWidget);
    },
  );

  group('unlock page: use another account', () {
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/local_auth'),
            (c) async => false,
          );
    });

    Future<ProviderContainer> pump(
      WidgetTester tester,
      _Session session, {
      required bool signOutWorks,
      bool settle = true,
    }) async {
      final router = GoRouter(
        initialLocation: '/device-unlock',
        routes: [
          GoRoute(
            path: '/device-unlock',
            builder: (_, _) => const DeviceUnlockPage(),
          ),
          GoRoute(path: '/login', builder: (_, _) => const Text('LOGIN')),
          GoRoute(path: '/admin', builder: (_, _) => const Text('ADMIN')),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appFlavorProvider.overrideWithValue(AppFlavor.admin),
            persistedSessionUserIdProvider.overrideWith((_) => session.userId),
            savedSessionStoreProvider.overrideWithValue(_Store()),
            deviceLockProvider.overrideWith(_LockedNotifier.new),
            authStateProvider.overrideWith(
              () => _AuthNotifier(session, signOutWorks: signOutWorks),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        // The auth check never resolves here: settling would run the page's
        // own wait out. A few frames are enough to start the auto-prompt.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }
      return ProviderScope.containerOf(
        tester.element(find.byType(DeviceUnlockPage)),
      );
    }

    testWidgets(
      'fingerprint passed while auth is still checking: lock stays on until '
      'auth resolves, then opens straight to the app',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/local_auth'),
              (c) async => true,
            );
        final c = await pump(
          tester,
          _Session('u1'),
          signOutWorks: true,
          settle: false,
        );
        // Auto-prompt passed; auth is still initial: still locked, no app yet.
        expect(c.read(deviceLockProvider).isLocked, isTrue);
        expect(find.text('ADMIN'), findsNothing);
        expect(find.text('LOGIN'), findsNothing);

        (c.read(authStateProvider.notifier) as _AuthNotifier).resolve(
          AuthState.authenticated(
            user: User(
              id: 'u1',
              email: 'ops@example.com',
              username: 'ops',
              createdAt: DateTime(2026),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(c.read(deviceLockProvider).isLocked, isFalse);
        expect(find.text('ADMIN'), findsOneWidget);
        expect(find.text('LOGIN'), findsNothing);
      },
    );

    testWidgets('sign-out works: gate opens and /login shows', (tester) async {
      final c = await pump(tester, _Session('u1'), signOutWorks: true);
      await tester.tap(find.text('Use another account'));
      await tester.pumpAndSettle();
      expect(find.text('LOGIN'), findsOneWidget);
      expect(c.read(deviceLockProvider).isLocked, isFalse);
    });

    testWidgets(
      'sign-out fails and the session stays: lock stays, error shown',
      (tester) async {
        final c = await pump(tester, _Session('u1'), signOutWorks: false);
        await tester.tap(find.text('Use another account'));
        await tester.pumpAndSettle();
        expect(find.text('LOGIN'), findsNothing);
        expect(find.byType(DeviceUnlockPage), findsOneWidget);
        expect(
          find.textContaining(
            'Could not sign out on this phone. Try again, or close and reopen the app.',
          ),
          findsOneWidget,
        );
        expect(c.read(deviceLockProvider).isLocked, isTrue);
      },
    );
  });
}
