import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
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
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(
        tester.element(find.byType(DeviceUnlockPage)),
      );
    }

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
          find.textContaining('Could not sign out on this phone'),
          findsOneWidget,
        );
        expect(c.read(deviceLockProvider).isLocked, isTrue);
      },
    );
  });
}
