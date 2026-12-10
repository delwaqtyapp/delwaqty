import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/login_page.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _RecordingAuthNotifier extends AuthStateNotifier {
  String? lastEmail;
  String? lastPassword;

  @override
  AuthState build() => const AuthState.unauthenticated();

  @override
  Future<void> signIn({required String email, required String password}) async {
    lastEmail = email;
    lastPassword = password;
  }
}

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

  /// Non-password sign-in (Google and similar).
  void forceAuthenticated() => state = AuthState.authenticated(user: _user);
}

class _ConfirmResendAuthNotifier extends AuthStateNotifier {
  String? lastResendEmail;

  @override
  AuthState build() => const AuthState.unauthenticated();

  @override
  Future<void> signIn({required String email, required String password}) async {
    state = const AuthState.error(message: 'Email not confirmed.');
  }

  @override
  Future<void> resendEmailConfirmation({required String email}) async {
    lastResendEmail = email;
  }
}

Widget _buildTestApp({
  required BiometricAuthStore store,
  required SharedPreferencesService prefsService,
  AuthStateNotifier Function()? notifier,
  AppFlavor flavor = AppFlavor.provider,
  List<dynamic> extra = const [],
}) {
  return ProviderScope(
    overrides: [
      appFlavorProvider.overrideWithValue(flavor),
      ...extra.cast(),
      authStateProvider.overrideWith(notifier ?? _FakeAuthNotifier.new),
      biometricAuthStoreProvider.overrideWithValue(store),
      sharedPreferencesProvider.overrideWithValue(prefsService),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('en'),
      home: LoginPage(),
    ),
  );
}

class _FakeSessionStore extends SavedSessionStore {
  _FakeSessionStore(this.list, {this.token = 'rt-1'});
  List<SavedLoginAccount> list;
  String token;
  final saved = <String>[];
  final removed = <String>[];
  var unlocks = 0;

  @override
  Future<List<SavedLoginAccount>> accounts() async => list;
  @override
  Future<bool> isSaved(String userId) async =>
      list.any((a) => a.userId == userId);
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
    list = [...list, SavedLoginAccount(userId: userId, label: label)];
    return true;
  }

  @override
  Future<UnlockResult> unlock(
    String userId, {
    required String promptMessage,
    String? cancelText,
  }) async {
    unlocks++;
    return UnlockResult(UnlockStatus.ok, token);
  }

  @override
  Future<void> remove(String userId) async {
    removed.add(userId);
    list = list.where((a) => a.userId != userId).toList();
  }

  @override
  Future<Map<String, String>> pendingRevokes() async => {};
}

class _FakeSessionService extends SavedSessionService {
  _FakeSessionService({this.needsPw = false});
  final bool needsPw;
  final revoked = <String>[];

  @override
  bool get needsPassword => needsPw;
  @override
  String? get currentRefreshToken => 'rt-now';
  @override
  String? get currentUserId => 'u1';
  @override
  String? get currentName => null;
  @override
  bool get currentIsGoogle => false;
  @override
  Future<bool> revokeRemote(String refreshToken) async {
    revoked.add(refreshToken);
    return true;
  }
}

class _LockedNotifier extends DeviceLockNotifier {
  @override
  DeviceLockState build() =>
      const DeviceLockState(unlocked: false, hasDeviceAccount: true);
}

class _RejectingNotifier extends _OkAuthNotifier {
  @override
  Future<SavedSignIn> signInWithSavedSession({
    required String userId,
    required String refreshToken,
  }) async => SavedSignIn.rejected;
}

class _SessionAuthNotifier extends _OkAuthNotifier {
  String? adopted;

  @override
  Future<SavedSignIn> signInWithSavedSession({
    required String userId,
    required String refreshToken,
  }) async {
    adopted = '$userId|$refreshToken';
    return SavedSignIn.ok;
  }
}

void main() {
  wipeTests();
  late BiometricAuthStore store;
  late SharedPreferencesService prefsService;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    store = BiometricAuthStore(const FlutterSecureStorage());
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefsService = SharedPreferencesService(
      await SharedPreferences.getInstance(),
    );
  });

  for (final flavor in AppFlavor.values) {
    testWidgets(
      'login has no back button when it is the root (${flavor.name})',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AuthBackButton), findsNothing);
      },
    );
  }

  testWidgets(
    'offers a resend-activation dialog when sign-in says the email is not confirmed',
    (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          prefsService: prefsService,
          notifier: _ConfirmResendAuthNotifier.new,
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mobile, username or email'),
        'a@b.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        '12345678',
      );

      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('Check your email'), findsOneWidget);
      expect(find.text('Resend activation email'), findsOneWidget);

      await tester.tap(find.text('Resend activation email'));
      await tester.pumpAndSettle();

      final notifier = ProviderScope.containerOf(
        tester.element(find.byType(LoginPage)),
      ).read(authStateProvider.notifier) as _ConfirmResendAuthNotifier;
      expect(notifier.lastResendEmail, 'a@b.com');
      final rendered = tester
          .widget<RichText>(
            find
                .descendant(
                  of: find.byType(SnackBar),
                  matching: find.byType(RichText),
                )
                .first,
          )
          .text
          .toPlainText();
      // The snackbar is a transient surface, so the address has to read as an
      // address there too: on its own line, whole, with no blank line above it.
      final clean = rendered.replaceAll(RegExp('[\u200B\u2066\u2069]'), '');
      expect(clean, contains('\na@b.com\n'));
      expect(
        clean.replaceAll(RegExp(r'\s+'), ' '),
        contains('We sent a confirmation link to a@b.com'),
      );
      expect(rendered.split('\n').first.trim(), isNotEmpty);
    },
  );

  for (final flavor in [
    AppFlavor.admin,
    AppFlavor.driver,
    AppFlavor.provider,
  ]) {
    group('saved sessions (${flavor.name})', () {
      void tall(WidgetTester tester) {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }

      Future<void> done(WidgetTester tester) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
      }

      List<dynamic> overrides(_FakeSessionStore s, [_FakeSessionService? v]) =>
          [
            savedSessionStoreProvider.overrideWithValue(s),
            savedSessionServiceProvider.overrideWithValue(
              v ?? _FakeSessionService(),
            ),
          ];

      testWidgets('returning user sees the saved-account card and the '
          'fingerprint opens once on launch', (tester) async {
        tall(tester);
        final sessions = _FakeSessionStore([
          const SavedLoginAccount(userId: 'u1', label: 'ops', name: 'Omar'),
        ]);
        final notifier = _SessionAuthNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
            notifier: () => notifier,
            extra: overrides(sessions),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Welcome back,'), findsOneWidget);
        expect(find.text('Omar'), findsOneWidget);
        expect(sessions.unlocks, 1);
        expect(notifier.adopted, 'u1|rt-1');
        await done(tester);
      });

      testWidgets('a rejected token falls back to the form with the account '
          'filled', (tester) async {
        tall(tester);
        final sessions = _FakeSessionStore([
          const SavedLoginAccount(userId: 'u1', label: 'ops'),
        ]);
        final notifier = _RejectingNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
            notifier: () => notifier,
            extra: overrides(sessions),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Welcome back,'), findsNothing);
        expect(find.text('ops'), findsOneWidget);
        expect(find.text('Sign In'), findsWidgets);
        await done(tester);
      });

      testWidgets('first successful sign-in offers to save, and yes stores '
          'a token entry (never a password)', (tester) async {
        tall(tester);
        final sessions = _FakeSessionStore(const []);
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
            notifier: _OkAuthNotifier.new,
            extra: overrides(sessions),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).at(0), 'ops');
        await tester.enterText(find.byType(TextFormField).at(1), 'pw-12345');
        await tester.tap(find.text('Sign In').first);
        await tester.pumpAndSettle();
        expect(find.text('Turn on fingerprint login?'), findsOneWidget);
        await tester.tap(find.text('Yes, turn on'));
        await tester.pumpAndSettle();
        expect(sessions.saved.single, 'u1|a@b.com');
        expect(await store.hasAnyCredentials(), isFalse);
        await done(tester);
      });

      testWidgets('not now switches the save control off, and it can be '
          'switched back on from the form', (tester) async {
        tall(tester);
        final sessions = _FakeSessionStore(const []);
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
            notifier: _OkAuthNotifier.new,
            extra: overrides(sessions),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
        await tester.enterText(find.byType(TextFormField).at(0), 'ops');
        await tester.enterText(find.byType(TextFormField).at(1), 'pw-12345');
        await tester.tap(find.text('Sign In').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Fingerprint save is off'), findsOneWidget);
        expect(sessions.saved, isEmpty);
        expect(prefsService.getBool(key: 'save_account_off_v1'), isTrue);
        expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
        expect(prefsService.getBool(key: 'save_account_off_v1'), isFalse);
        await done(tester);
      });

      testWidgets('a session restored by the app never opens the app lock', (
        tester,
      ) async {
        tall(tester);
        final sessions = _FakeSessionStore(const []);
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
            notifier: _OkAuthNotifier.new,
            extra: [
              ...overrides(sessions),
              deviceLockProvider.overrideWith(_LockedNotifier.new),
            ],
          ),
        );
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(LoginPage)),
        );
        expect(container.read(deviceLockProvider).isLocked, isTrue);
        (container.read(authStateProvider.notifier) as _OkAuthNotifier)
            .forceAuthenticated();
        await tester.pumpAndSettle();
        expect(container.read(deviceLockProvider).isLocked, isTrue);
        await done(tester);
      });

      testWidgets('a sign-in the member pressed here opens the app lock', (
        tester,
      ) async {
        tall(tester);
        final sessions = _FakeSessionStore(const []);
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
            notifier: _OkAuthNotifier.new,
            extra: [
              ...overrides(sessions),
              deviceLockProvider.overrideWith(_LockedNotifier.new),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).at(0), 'ops');
        await tester.enterText(find.byType(TextFormField).at(1), 'pw-12345');
        await tester.tap(find.text('Sign In').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(LoginPage)),
        );
        expect(container.read(deviceLockProvider).isLocked, isFalse);
        await done(tester);
      });

      testWidgets('legacy stored passwords are wiped and the identifier is '
          'prefilled', (tester) async {
        tall(tester);
        await store.saveCredentials(
          userId: 'old',
          identifier: '01001112233',
          password: 'secret',
        );
        final sessions = _FakeSessionStore(const []);
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
            extra: overrides(sessions),
          ),
        );
        await tester.pumpAndSettle();
        expect(await store.hasAnyCredentials(), isFalse);
        expect(find.text('01001112233'), findsOneWidget);
        await done(tester);
      });

      testWidgets('fingerprint button tells the user to sign in once when '
          'nothing is saved', (tester) async {
        tall(tester);
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: flavor,
            extra: overrides(_FakeSessionStore(const [])),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.fingerprint_rounded).last);
        await tester.pumpAndSettle();
        expect(find.textContaining('Sign in once first'), findsOneWidget);
        await done(tester);
      });
    });
  }

  group('customer saved sessions', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
    });
    void tall(WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('customer legacy stored password is wiped and the identifier '
        'prefilled', (tester) async {
      tall(tester);
      await store.saveCredentials(
        userId: 'old',
        identifier: '01001112233',
        password: 'secret',
      );
      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          prefsService: prefsService,
          flavor: AppFlavor.customer,
          extra: [
            savedSessionStoreProvider.overrideWithValue(
              _FakeSessionStore(const []),
            ),
            savedSessionServiceProvider.overrideWithValue(
              _FakeSessionService(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(await store.hasAnyCredentials(), isFalse);
      expect(find.text('01001112233'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets(
      'returning user sees the welcome card; fingerprint opens on launch',
      (tester) async {
        tall(tester);
        final sessions = _FakeSessionStore([
          const SavedLoginAccount(
            userId: 'u1',
            label: 'elmasry',
            name: 'Elsayed',
          ),
        ]);
        final notifier = _SessionAuthNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            store: store,
            prefsService: prefsService,
            flavor: AppFlavor.customer,
            notifier: () => notifier,
            extra: [
              savedSessionStoreProvider.overrideWithValue(sessions),
              savedSessionServiceProvider.overrideWithValue(
                _FakeSessionService(),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Welcome back,'), findsOneWidget);
        expect(find.text('Elsayed'), findsOneWidget);
        expect(find.text('Sign in with fingerprint'), findsOneWidget);
        expect(find.text('Use password instead'), findsOneWidget);
        // The system sheet opened once by itself.
        expect(sessions.unlocks, 1);
        expect(notifier.adopted, 'u1|rt-1');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
      },
    );

    testWidgets('use password instead shows the form with the account filled', (
      tester,
    ) async {
      tall(tester);
      final sessions = _FakeSessionStore([
        const SavedLoginAccount(
          userId: 'u1',
          label: 'elmasry',
          needsSignIn: true,
        ),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          prefsService: prefsService,
          flavor: AppFlavor.customer,
          extra: [
            savedSessionStoreProvider.overrideWithValue(sessions),
            savedSessionServiceProvider.overrideWithValue(
              _FakeSessionService(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(sessions.unlocks, 0);
      await tester.tap(find.text('Use password instead'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back,'), findsNothing);
      expect(find.text('elmasry'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('several accounts: switch sheet lists them and adds another', (
      tester,
    ) async {
      tall(tester);
      final sessions = _FakeSessionStore([
        const SavedLoginAccount(
          userId: 'u1',
          label: 'a@b.com',
          name: 'Amal',
          needsSignIn: true,
        ),
        const SavedLoginAccount(
          userId: 'u2',
          label: 'c@d.com',
          name: 'Omar',
          needsSignIn: true,
        ),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          prefsService: prefsService,
          flavor: AppFlavor.customer,
          extra: [
            savedSessionStoreProvider.overrideWithValue(sessions),
            savedSessionServiceProvider.overrideWithValue(
              _FakeSessionService(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch account'));
      await tester.pumpAndSettle();
      expect(find.text('Amal'), findsWidgets);
      expect(find.text('Omar'), findsNWidgets(2));
      await tester.tap(find.text('Add another account'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back,'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a Google account without a password is offered one', (
      tester,
    ) async {
      tall(tester);
      final sessions = _FakeSessionStore(const []);
      final notifier = _OkAuthNotifier();
      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          prefsService: prefsService,
          flavor: AppFlavor.customer,
          notifier: () => notifier,
          extra: [
            savedSessionStoreProvider.overrideWithValue(sessions),
            savedSessionServiceProvider.overrideWithValue(
              _FakeSessionService(needsPw: true),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      notifier.forceAuthenticated();
      await tester.pumpAndSettle();
      expect(find.text('Set a password'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      // Then the one-time fingerprint question, with the stays-signed-in wording.
      expect(find.text('Turn on fingerprint login?'), findsOneWidget);
      expect(find.textContaining('stays signed in'), findsOneWidget);
      await tester.tap(find.text('Yes, turn on'));
      await tester.pumpAndSettle();
      expect(sessions.saved.single, 'u1|a@b.com');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('removing the account revokes on the server then deletes it', (
      tester,
    ) async {
      tall(tester);
      final sessions = _FakeSessionStore([
        const SavedLoginAccount(userId: 'u1', label: 'elmasry'),
      ]);
      final svc = _FakeSessionService();
      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          prefsService: prefsService,
          flavor: AppFlavor.customer,
          notifier: () => _SessionAuthNotifier(),
          extra: [
            savedSessionStoreProvider.overrideWithValue(sessions),
            savedSessionServiceProvider.overrideWithValue(svc),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove this account from this phone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(svc.revoked, ['rt-1']);
      expect(sessions.removed, ['u1']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  });
}

void wipeTests() {
  test('legacy saved credentials are wiped once, then left alone', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{
      'saved_accounts': '[]',
    });
    final prefs = await SharedPreferences.getInstance();
    final store = BiometricAuthStore(const FlutterSecureStorage());
    await store.saveCredentials(userId: 'u', identifier: 'a', password: 'p');

    await wipeLegacySavedCredentialsOnce(prefs);
    expect(await store.hasAnyCredentials(), isFalse);
    expect(prefs.getString('saved_accounts'), isNull);

    await store.saveCredentials(userId: 'u', identifier: 'a', password: 'p');
    await wipeLegacySavedCredentialsOnce(prefs);
    expect(await store.hasAnyCredentials(), isTrue);
  });

  test(
    'startup migration deletes stored passwords and keeps the identifier',
    () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = BiometricAuthStore(const FlutterSecureStorage());
      await store.saveCredentials(userId: 'u', identifier: 'a', password: 'p');

      await migrateLegacyPasswordsAtStartup(prefs);
      expect(await store.hasAnyCredentials(), isFalse);
      expect(prefs.getString(legacyPrefillSlot), 'a');

      await migrateLegacyPasswordsAtStartup(prefs);
      expect(prefs.getString(legacyPrefillSlot), 'a');
    },
  );
}
