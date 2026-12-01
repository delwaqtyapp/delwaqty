import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/privacy/fingerprint_login_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(user: authUser);
}

class _Store extends SavedSessionStore {
  _Store({this.isOn = false, this.canUse = true});
  bool isOn;
  bool canUse;
  final saved = <String>[];
  final removed = <String>[];
  String? lastLabel;
  @override
  Future<bool> available() async => canUse;
  @override
  Future<bool> isSaved(String userId) async => isOn;
  @override
  Future<List<SavedLoginAccount>> accounts() async => const [];
  @override
  Future<bool> save({
    required String userId,
    required String label,
    required String refreshToken,
    String? promptMessage,
    String? name,
    bool google = false,
  }) async {
    saved.add('$userId|$refreshToken');
    lastLabel = label;
    isOn = true;
    return true;
  }

  @override
  Future<void> remove(String userId) async {
    removed.add(userId);
    isOn = false;
  }
}

class _Service extends SavedSessionService {
  @override
  String? get currentRefreshToken => 'rt-1';
  @override
  String? get currentName => null;
  @override
  bool get currentIsGoogle => false;
}

late User authUser;

final baseUser = User(
  id: 'user-123',
  email: 'phone_201001112233@delwaqty.app',
  phone: '+201001112233',
  createdAt: DateTime(2024, 1, 15),
);

Widget _app(_Store store) => ProviderScope(
  overrides: [
    savedSessionStoreProvider.overrideWithValue(store),
    savedSessionServiceProvider.overrideWithValue(_Service()),
    authStateProvider.overrideWith(_FakeAuthNotifier.new),
  ],
  child: const MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: Locale('en'),
    home: FingerprintLoginPage(),
  ),
);

void _mockLocalAuth(WidgetTester tester, {required bool ok}) {
  const channel = MethodChannel('plugins.flutter.io/local_auth');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'authenticate':
            return ok;
          case 'isDeviceSupported':
          case 'canCheckBiometrics':
            return true;
          case 'getAvailableBiometrics':
            return <String>['fingerprint'];
          default:
            return null;
        }
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
}

bool _on(WidgetTester t) =>
    t.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

void main() {
  setUp(() {
    authUser = baseUser;
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  testWidgets('switch is off when no session is saved', (tester) async {
    await tester.pumpWidget(_app(_Store()));
    await tester.pumpAndSettle();
    expect(_on(tester), isFalse);
  });

  testWidgets('switch is on when this phone holds a saved session', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_Store(isOn: true)));
    await tester.pumpAndSettle();
    expect(_on(tester), isTrue);
  });

  testWidgets('turning on saves the session token with the phone identifier, '
      'no password prompt', (tester) async {
    final store = _Store();
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(store.saved, ['user-123|rt-1']);
    expect(store.lastLabel, '+201001112233');
    expect(find.byType(TextFormField), findsNothing);
    expect(_on(tester), isTrue);
  });

  testWidgets('turning on when the phone cannot use it shows the message', (
    tester,
  ) async {
    final store = _Store(canUse: false);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(store.saved, isEmpty);
    expect(_on(tester), isFalse);
    expect(
      find.text('Biometric authentication is not available on this device'),
      findsOneWidget,
    );
  });

  testWidgets('turning off needs the phone lock, then removes the session', (
    tester,
  ) async {
    _mockLocalAuth(tester, ok: true);
    final store = _Store(isOn: true);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(store.removed, ['user-123']);
    expect(_on(tester), isFalse);
  });

  testWidgets('turning off is refused when the phone lock fails', (
    tester,
  ) async {
    _mockLocalAuth(tester, ok: false);
    final store = _Store(isOn: true);
    await tester.pumpWidget(_app(store));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(store.removed, isEmpty);
    expect(_on(tester), isTrue);
  });
}
