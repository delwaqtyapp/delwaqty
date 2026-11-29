import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthSessionUrlResponse, GoTrueClient;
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
import 'package:delwaqty/services/supabase/auth_link_guard.dart';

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
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AuthLinkGuard.resetForTest();
    resetActivationForTest();
  });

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
              () => _SessionArrives(arrivesOnTry: 1),
            ),
          ],
          body: (context, ref) => ElevatedButton(
            onPressed: () => handleEmailActivatedDeepLink(
              ref,
              navigatorKey: navKey,
              router: router,
              wait: const Duration(milliseconds: 50),
            ),
            child: const Text('link'),
          ),
        ),
      );
      AuthLinkGuard.record('u1');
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
              wait: const Duration(milliseconds: 50),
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

  group('activation link, foreign session', () {
    testWidgets('exchange for another user: no celebration, old path', (
      t,
    ) async {
      final navKey = GlobalKey<NavigatorState>();
      final router = GoRouter(
        navigatorKey: navKey,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('start')),
          GoRoute(path: '/home', builder: (_, _) => const Text('home')),
          GoRoute(path: '/login', builder: (_, _) => const Text('login')),
        ],
      );
      AuthLinkGuard.record('someone-else');
      await t.pumpWidget(
        _app(
          navKey: navKey,
          router: router,
          overrides: [
            authStateProvider.overrideWith(
              () => _SessionArrives(arrivesOnTry: 1),
            ),
          ],
          body: (context, ref) => ElevatedButton(
            onPressed: () => handleEmailActivatedDeepLink(
              ref,
              navigatorKey: navKey,
              router: router,
              wait: const Duration(milliseconds: 50),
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
      expect(find.text('Your account is active.'), findsNothing);
      expect(find.text('login'), findsOneWidget);
    });
  });

  group('AuthLinkGuard (login fixation)', () {
    test('only a PKCE code or an error link is exchangeable', () {
      bool ok(String u) => AuthLinkGuard.isExchangeable(Uri.parse(u));
      expect(ok('io.delwaqty://login-callback/activated?code=abc'), isTrue);
      expect(
        ok('io.delwaqty://login-callback#error=x&error_code=otp_expired'),
        isFalse,
      );
      // Mixed links: a code next to tokens is rejected outright.
      expect(
        ok(
          'io.delwaqty://login-callback?code=x#access_token=A&refresh_token=B',
        ),
        isFalse,
      );
      expect(
        ok(
          'io.delwaqty://login-callback?code=x&access_token=A&refresh_token=B',
        ),
        isFalse,
      );
      expect(
        ok('io.delwaqty://login-callback?error=e&code=x#access_token=A'),
        isFalse,
      );
      expect(ok('https://login-callback/?code=x'), isFalse);
      expect(ok('io.delwaqty://evil?code=x'), isFalse);
      expect(ok('io.delwaqty.admin://login-callback?code=x'), isTrue);
      // Crafted links carrying someone else's tokens never become a session.
      expect(
        ok(
          'io.delwaqty://login-callback/activated#access_token=a&refresh_token=b&expires_in=1&token_type=bearer',
        ),
        isFalse,
      );
      expect(
        ok(
          'io.delwaqty://login-callback/activated?access_token=a&refresh_token=b',
        ),
        isFalse,
      );
      expect(
        ok('io.delwaqty://login-callback/activated?token_hash=h&type=signup'),
        isFalse,
      );
      expect(ok('io.delwaqty://login-callback/activated'), isFalse);
    });

    test('handle never calls the exchange for a fragment-token link', () async {
      var called = 0;
      Future<AuthSessionUrlResponse> fake(Uri _) async {
        called++;
        throw StateError('must not run');
      }

      // `auth` is unused when an exchange override is given.
      final auth = GoTrueClient(url: 'http://localhost', headers: const {});
      await AuthLinkGuard.handle(
        auth,
        Uri.parse(
          'io.delwaqty://login-callback/activated#access_token=a&refresh_token=b',
        ),
        exchange: fake,
      );
      await AuthLinkGuard.handle(
        auth,
        Uri.parse('io.delwaqty://login-callback/activated?token_hash=h'),
        exchange: fake,
      );
      expect(called, 0);
      expect(AuthLinkGuard.hasRecentExchange(), isFalse);
      await AuthLinkGuard.handle(
        auth,
        Uri.parse('io.delwaqty://login-callback/activated?code=abc'),
        exchange: fake,
      );
      expect(called, 1); // the code link does reach the exchange (and fails)
      expect(AuthLinkGuard.hasRecentExchange(), isFalse);
    });
  });

  group('AuthLinkGuard sanitizing', () {
    test('the SDK only ever sees the code', () {
      final u = AuthLinkGuard.sanitized(
        Uri.parse('io.delwaqty://login-callback/activated?code=abc&x=1#frag=1'),
      );
      expect(u.toString(), 'io.delwaqty://login-callback/activated?code=abc');
    });

    test('a non-activation exchange is recorded with its own path', () async {
      AuthLinkGuard.record('u1', path: '/');
      final r = await AuthLinkGuard.waitForExchange(
        timeout: const Duration(milliseconds: 10),
      );
      expect(r?.path, '/');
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
