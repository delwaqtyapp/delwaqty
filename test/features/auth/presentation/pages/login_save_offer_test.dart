import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/login_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The reported defect: log in with the password, log out, tap the
/// fingerprint, and the login screen answers "sign in once first" to someone
/// who just did. The account was never saved, because the save offer ran on a
/// page the router had already replaced with /home.
///
/// This holds the timing that produces it: the page is replaced while the
/// first secure-storage read of the save path is still in flight. The offer
/// must survive that and still store the token.
class _OkAuthNotifier extends AuthStateNotifier {
  static final _user = User(
    id: 'u1',
    email: 'a@b.com',
    fullName: 'A',
    userType: UserType.customer,
    createdAt: DateTime(2024),
  );

  @override
  AuthState build() => const AuthState.unauthenticated();

  @override
  Future<void> signIn({required String email, required String password}) async {
    state = AuthState.authenticated(user: _user);
  }
}

class _FakeSessionService extends SavedSessionService {
  @override
  bool get needsPassword => false;
  @override
  String? get currentRefreshToken => 'rt-now';
  @override
  String? get currentUserId => 'u1';
  @override
  String? get currentName => null;
  @override
  bool get currentIsGoogle => false;
}

/// Holds [isSaved] open until the test releases it, which is the window in
/// which the real app has already left the login page.
class _GatedStore extends SavedSessionStore {
  final _gate = Completer<void>();
  final saved = <String>[];

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<List<SavedLoginAccount>> accounts() async => const [];

  @override
  Future<bool> isSaved(String userId) async {
    await _gate.future;
    return false;
  }

  @override
  Future<bool> available() async => true;

  @override
  Future<bool> save({
    required String userId,
    required String label,
    required String refreshToken,
    String? promptMessage,
    String? name,
    bool google = false,
  }) async {
    saved.add('$userId|$label');
    return true;
  }
}

void main() {
  late BiometricAuthStore legacy;
  late SharedPreferencesService prefsService;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{});
    legacy = BiometricAuthStore(const FlutterSecureStorage());
    prefsService = SharedPreferencesService(
      await SharedPreferences.getInstance(),
    );
  });

  Widget buildApp({
    required GlobalKey<NavigatorState> nav,
    required _GatedStore store,
  }) => ProviderScope(
    overrides: [
      appFlavorProvider.overrideWithValue(AppFlavor.customer),
      authStateProvider.overrideWith(_OkAuthNotifier.new),
      biometricAuthStoreProvider.overrideWithValue(legacy),
      sharedPreferencesProvider.overrideWithValue(prefsService),
      savedSessionStoreProvider.overrideWithValue(store),
      savedSessionServiceProvider.overrideWithValue(_FakeSessionService()),
    ],
    child: MaterialApp(
      navigatorKey: nav,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const LoginPage(),
    ),
  );

  testWidgets('the save offer survives the login page being replaced by home', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final nav = GlobalKey<NavigatorState>();
    final store = _GatedStore();
    await tester.pumpWidget(buildApp(nav: nav, store: store));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'ops');
    await tester.enterText(find.byType(TextFormField).at(1), 'pw-12345');
    await tester.tap(find.text('Sign In').first);
    await tester.pump();

    // The router's redirect for an authenticated member is /home, and its
    // listener is registered before this page's.
    nav.currentState!.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('home')),
      ),
    );
    // One pump leaves the login route in the tree, still animating out. The
    // state this test is about is the one after the swap: the page gone.
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsNothing);
    expect(find.text('home'), findsOneWidget);

    // The secure-storage read finally answers, with the page already gone.
    store.release();
    await tester.pumpAndSettle();

    expect(find.text('Turn on fingerprint login?'), findsOneWidget);
    await tester.tap(find.text('Yes, turn on'));
    await tester.pumpAndSettle();
    expect(store.saved, <String>['u1|a@b.com']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
