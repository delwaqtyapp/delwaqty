import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/email_verified_dialog.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/verified_celebration_gate.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

User _user({String role = 'customer', bool badge = false, DateTime? badgeAt}) =>
    User(
      id: 'u1',
      email: 'a@b.com',
      fullName: 'A',
      userType: UserType.customer,
      role: role,
      verifiedBadge: badge,
      verifiedBadgeAt: badgeAt,
      createdAt: DateTime(2024),
    );

class _SessionArrives extends AuthStateNotifier {
  _SessionArrives({required this.arrivesOnTry});
  final int arrivesOnTry;
  int tries = 0;

  @override
  AuthState build() => const AuthState.unauthenticated();

  @override
  Future<void> checkAuthStatus() async {
    tries++;
    state = tries >= arrivesOnTry
        ? AuthState.authenticated(user: _user())
        : const AuthState.unauthenticated();
  }
}

class _FixedUser extends AuthStateNotifier {
  _FixedUser(this.user);
  final User user;

  @override
  AuthState build() => AuthState.authenticated(user: user);
}

Widget _app({
  required GlobalKey<NavigatorState> navKey,
  required GoRouter router,
  required List<Override> overrides,
  required Widget Function(BuildContext, WidgetRef) body,
}) {
  return ProviderScope(
    overrides: overrides,
    child: Consumer(
      builder: (context, ref, _) => MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        builder: (context, child) => Stack(
          children: [
            child!,
            Positioned(top: 0, left: 0, child: body(context, ref)),
          ],
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('activation link', () {
    testWidgets('keeps the session, goes home, celebrates once', (t) async {
      final navKey = GlobalKey<NavigatorState>();
      final router = GoRouter(
        navigatorKey: navKey,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('start')),
          GoRoute(path: '/home', builder: (_, _) => const Text('home')),
          GoRoute(path: '/login', builder: (_, _) => const Text('login')),
        ],
      );
      await t.pumpWidget(
        _app(
          navKey: navKey,
          router: router,
          overrides: [
            authStateProvider.overrideWith(
              () => _SessionArrives(arrivesOnTry: 2),
            ),
          ],
          body: (context, ref) => ElevatedButton(
            onPressed: () => handleEmailActivatedDeepLink(
              ref,
              navigatorKey: navKey,
              router: router,
              retryEvery: const Duration(milliseconds: 10),
            ),
            child: const Text('link'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('link'));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(find.text('Your account is active.'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('activated_celebration_continue')),
        findsOneWidget,
      );

      await t.tap(find.byKey(const ValueKey('activated_celebration_continue')));
      await t.pumpAndSettle();
      expect(find.text('Your account is active.'), findsNothing);

      // The same link again (stream and cold start): no second celebration.
      await t.tap(find.text('link'));
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(find.text('Your account is active.'), findsNothing);
    });

    testWidgets('no session: falls back to login and the plain dialog', (
      t,
    ) async {
      final navKey = GlobalKey<NavigatorState>();
      final router = GoRouter(
        navigatorKey: navKey,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('start')),
          GoRoute(path: '/login', builder: (_, _) => const Text('login')),
        ],
      );
      await t.pumpWidget(
        _app(
          navKey: navKey,
          router: router,
          overrides: [
            authStateProvider.overrideWith(
              () => _SessionArrives(arrivesOnTry: 99),
            ),
          ],
          body: (context, ref) => ElevatedButton(
            onPressed: () => handleEmailActivatedDeepLink(
              ref,
              navigatorKey: navKey,
              router: router,
              retryEvery: const Duration(milliseconds: 10),
              maxTries: 3,
            ),
            child: const Text('link'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('link'));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.pumpAndSettle();
      expect(find.text('login'), findsOneWidget);
      expect(find.text('Your account is active.'), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.text(
          AppLocalizations.of(t.element(find.byType(AlertDialog)))
              .emailVerifiedTitle,
        ),
        findsOneWidget,
      );
    });
  });

  group('verified celebration', () {
    final now = DateTime(2026, 11, 29, 14);
    test('only a fresh grant on a verifiable role counts', () {
      expect(
        shouldCelebrateVerified(
          _user(
            role: 'driver',
            badge: true,
            badgeAt: now.subtract(const Duration(days: 2)),
          ),
          now,
        ),
        isTrue,
      );
      expect(
        shouldCelebrateVerified(
          _user(
            role: 'driver',
            badge: true,
            badgeAt: now.subtract(const Duration(days: 8)),
          ),
          now,
        ),
        isFalse,
      );
      expect(
        shouldCelebrateVerified(
          _user(role: 'provider', badge: false, badgeAt: now),
          now,
        ),
        isFalse,
      );
      expect(
        shouldCelebrateVerified(
          _user(role: 'customer', badge: true, badgeAt: now),
          now,
        ),
        isFalse,
      );
      expect(
        shouldCelebrateVerified(_user(role: 'merchant', badge: true), now),
        isFalse,
      );
    });

    testWidgets('gate shows once per grant, without a download button', (
      t,
    ) async {
      final user = _user(
        role: 'merchant',
        badge: true,
        badgeAt: DateTime.now().subtract(const Duration(hours: 1)),
      );
      Widget build() => ProviderScope(
        overrides: [authStateProvider.overrideWith(() => _FixedUser(user))],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: Scaffold(body: VerifiedCelebrationGate()),
        ),
      );
      await t.pumpWidget(build());
      await t.pumpAndSettle();
      expect(find.text('Your account is verified.'), findsOneWidget);
      expect(
        find.text('Your account is now verified as a merchant.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('work_approved_download')),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('verified_celebration_great')));
      await t.pumpAndSettle();

      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(build());
      await t.pumpAndSettle();
      expect(find.text('Your account is verified.'), findsNothing);
    });
  });
}
