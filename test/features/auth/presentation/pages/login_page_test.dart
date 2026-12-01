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

/// The password-based saved accounts below are the flow of the non-customer
/// apps; the customer app uses fingerprint-locked session tokens (see the
/// "customer saved sessions" group).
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
    'fingerprint button tells the user to sign in once when nothing is saved',
    (tester) async {
      await store.saveCredentials(
        userId: 'user-1',
        identifier: '01001112233',
        password: 'secret',
      );
      await store.clearForUser('user-1');

      await tester.pumpWidget(
        _buildTestApp(store: store, prefsService: prefsService),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.fingerprint_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.fingerprint_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sign in once first'), findsOneWidget);
    },
  );

  Future<void> signInWith(WidgetTester tester, String id, String pw) async {
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile, username or email'),
      id,
    );
    if (pw.isNotEmpty) {
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        pw,
      );
    }
  }

  void mockLocalAuth({required bool supported}) {
    const channel = MethodChannel('plugins.flutter.io/local_auth');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'isDeviceSupported':
              return supported;
            case 'canCheckBiometrics':
              return false;
            case 'getAvailableBiometrics':
              return <String>[];
            case 'authenticate':
              return true;
            default:
              return null;
          }
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
  }

  testWidgets('accepting the save dialog stores the account', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        store: store,
        prefsService: prefsService,
        notifier: _OkAuthNotifier.new,
      ),
    );
    await tester.pumpAndSettle();
    await signInWith(tester, 'a@b.com', 'pw-12345');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Save this account on this device?'), findsOneWidget);
    await tester.tap(find.text('Save account'));
    await tester.pumpAndSettle();
    final creds = await store.credentialsForIdentifier('a@b.com');
    expect(creds?.password, 'pw-12345');
  });

  testWidgets('declining the save dialog stores nothing', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        store: store,
        prefsService: prefsService,
        notifier: _OkAuthNotifier.new,
      ),
    );
    await tester.pumpAndSettle();
    await signInWith(tester, 'a@b.com', 'pw-12345');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No thanks'));
    await tester.pumpAndSettle();
    expect(await store.hasAnyCredentials(), isFalse);
    expect(await store.savedIdentifiers(), isEmpty);
  });

  testWidgets('a saved account is refreshed in place without a dialog', (
    tester,
  ) async {
    await store.saveCredentials(
      userId: 'u1',
      identifier: 'a@b.com',
      password: 'old-pass-1',
    );
    await tester.pumpWidget(
      _buildTestApp(
        store: store,
        prefsService: prefsService,
        notifier: _OkAuthNotifier.new,
      ),
    );
    await tester.pumpAndSettle();
    await signInWith(tester, 'a@b.com', 'new-pass-2');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Save this account on this device?'), findsNothing);
    expect((await store.credentialsFor('u1'))?.password, 'new-pass-2');
  });

  testWidgets(
    'a non-password sign-in never asks to save, even with text in the field',
    (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          prefsService: prefsService,
          notifier: _OkAuthNotifier.new,
        ),
      );
      await tester.pumpAndSettle();
      await signInWith(tester, 'a@b.com', 'typed-but-unused');
      (ProviderScope.containerOf(tester.element(find.byType(LoginPage))).read(
        authStateProvider.notifier,
      ) as _OkAuthNotifier).forceAuthenticated();
      await tester.pumpAndSettle();
      expect(find.text('Save this account on this device?'), findsNothing);
      expect(await store.hasAnyCredentials(), isFalse);
    },
  );

  testWidgets('a sign-in without a password leaves saved entries untouched', (
    tester,
  ) async {
    await store.saveCredentials(
      userId: 'u1',
      identifier: 'a@b.com',
      password: 'keep-me-1',
    );
    await tester.pumpWidget(
      _buildTestApp(
        store: store,
        prefsService: prefsService,
        notifier: _OkAuthNotifier.new,
      ),
    );
    await tester.pumpAndSettle();
    await signInWith(tester, 'a@b.com', '');
    (ProviderScope.containerOf(
      tester.element(find.byType(LoginPage)),
    ).read(authStateProvider.notifier) as _OkAuthNotifier).forceAuthenticated();
    await tester.pumpAndSettle();
    expect(find.text('Save this account on this device?'), findsNothing);
    expect((await store.credentialsFor('u1'))?.password, 'keep-me-1');
  });

  testWidgets('without a device lock a tap only fills the identifier', (
    tester,
  ) async {
    mockLocalAuth(supported: false);
    await store.saveCredentials(
      userId: 'u1',
      identifier: 'sayed.m',
      password: 'pw-12345',
    );
    await tester.pumpWidget(
      _buildTestApp(
        store: store,
        prefsService: prefsService,
        notifier: _RecordingAuthNotifier.new,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.people_alt_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('sayed.m').last);
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(LoginPage)),
    ).read(authStateProvider.notifier) as _RecordingAuthNotifier;
    expect(notifier.lastEmail, isNull);
    expect(find.text('sayed.m'), findsOneWidget);
  });

  testWidgets('removing a saved account deletes its secure entry', (
    tester,
  ) async {
    await store.saveCredentials(
      userId: 'u1',
      identifier: 'sayed.m',
      password: 'pw-12345',
    );
    await tester.pumpWidget(
      _buildTestApp(store: store, prefsService: prefsService),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.people_alt_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(await store.hasAnyCredentials(), isFalse);
    expect(find.byIcon(Icons.people_alt_rounded), findsNothing);
  });

  testWidgets('no saved-accounts button when nothing is saved', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(store: store, prefsService: prefsService),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.people_alt_rounded), findsNothing);
  });

  testWidgets('saved accounts button opens a popup listing identifiers only', (
    tester,
  ) async {
    await store.saveCredentials(
      userId: 'user-1',
      identifier: '01001112233',
      password: 'secret-pass',
    );
    await tester.pumpWidget(
      _buildTestApp(store: store, prefsService: prefsService),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.people_alt_rounded));
    await tester.pumpAndSettle();
    expect(find.text('01001112233'), findsOneWidget);
    expect(find.textContaining('secret-pass'), findsNothing);
  });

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
      expect(
        find.textContaining('We sent a confirmation link to a@b.com'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'biometric login replays the stored login identifier, never an email (441)',
    (tester) async {
      const channel = MethodChannel('plugins.flutter.io/local_auth');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'canCheckBiometrics':
              case 'isDeviceSupported':
                return true;
              case 'getAvailableBiometrics':
                return <String>['fingerprint'];
              case 'authenticate':
                return true;
              default:
                return null;
            }
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await store.saveCredentials(
        userId: 'user-1',
        identifier: '01001112233',
        password: 'secret',
      );

      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          prefsService: prefsService,
          notifier: _RecordingAuthNotifier.new,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.fingerprint_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.fingerprint_rounded));
      await tester.pumpAndSettle();

      final notifier = ProviderScope.containerOf(
        tester.element(find.byType(LoginPage)),
      ).read(authStateProvider.notifier) as _RecordingAuthNotifier;
      expect(notifier.lastEmail, '01001112233');
      expect(notifier.lastPassword, 'secret');
    },
  );

  testWidgets('biometric login ignores a legacy email-keyed credential (441)', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/local_auth');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'canCheckBiometrics':
            case 'isDeviceSupported':
              return true;
            case 'getAvailableBiometrics':
              return <String>['fingerprint'];
            case 'authenticate':
              return true;
            default:
              return null;
          }
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    const storage = FlutterSecureStorage();
    await storage.write(
      key: 'auth_biometric_user-1',
      value: '{"email":"phone_201001112233@delwaqty.app","password":"secret","userId":"user-1"}',
    );
    await storage.write(key: 'auth_biometric_active_user', value: 'user-1');
    await storage.write(key: 'auth_biometric_index', value: '["user-1"]');

    await tester.pumpWidget(
      _buildTestApp(
        store: store,
        prefsService: prefsService,
        notifier: _RecordingAuthNotifier.new,
      ),
    );
    await tester.pumpAndSettle();

    // The only stored credential is email-keyed: discarded on read,
    // so no fingerprint sign-in happens.
    await tester.tap(find.byIcon(Icons.fingerprint_rounded));
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(LoginPage)),
    ).read(authStateProvider.notifier) as _RecordingAuthNotifier;
    expect(notifier.lastEmail, isNull);
  });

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
}
