import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/privacy/fingerprint_login_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../../../helpers/golden_harness.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(user: authUser);
}

class _Store extends SavedSessionStore {
  _Store({this.isOn = false, this.canUse = true, this.others = const []});
  List<SavedLoginAccount> others;
  final pending = <String>[];
  UnlockResult unlockResult = const UnlockResult(UnlockStatus.ok, 'tok-b');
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
  Future<List<SavedLoginAccount>> accounts() async => [
    if (isOn)
      const SavedLoginAccount(userId: 'user-123', label: '+201001112233'),
    ...others,
  ];

  @override
  Future<UnlockResult> unlock(
    String userId, {
    required String promptMessage,
    String? cancelText,
  }) async => unlockResult;

  @override
  Future<void> addPendingRevoke(String userId, String refreshToken) async =>
      pending.add('$userId|$refreshToken');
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
    if (userId == 'user-123') isOn = false;
    others = others.where((a) => a.userId != userId).toList();
  }
}

class _Service extends SavedSessionService {
  _Service({this.revokeOk = true});
  final bool revokeOk;
  final revoked = <String>[];
  @override
  Future<bool> revokeRemote(String refreshToken) async {
    revoked.add(refreshToken);
    return revokeOk;
  }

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

Widget _app(
  _Store store, {
  _Service? service,
  Locale locale = const Locale('en'),
  double textScale = 1.0,
}) => ProviderScope(
  overrides: [
    savedSessionStoreProvider.overrideWithValue(store),
    savedSessionServiceProvider.overrideWithValue(service ?? _Service()),
    authStateProvider.overrideWith(_FakeAuthNotifier.new),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    theme: locale.languageCode == 'ar'
        ? AppTheme.lightTheme(fontFamily: 'Cairo')
        : null,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: const FingerprintLoginPage(),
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
  setUpAll(() async {
    final font = FontLoader('Cairo')
      ..addFont(rootBundle.load('fonts/Cairo-400.ttf'))
      ..addFont(rootBundle.load('fonts/Cairo-700.ttf'));
    await font.load();
  });

  setUp(() {
    authUser = baseUser;
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  for (final textScale in [1.0, 2.0]) {
    testWidgets(
      '320dp ${textScale}x Arabic keeps the fingerprint app-bar title whole',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _app(_Store(), locale: const Locale('ar'), textScale: textScale),
        );
        await tester.pumpAndSettle();

        final title = find.descendant(
          of: find.byType(AppBar),
          matching: find.text('تسجيل الدخول بالبصمة'),
        );
        expect(title, findsOneWidget);
        final titleWidget = tester.widget<Text>(title);
        expect(titleWidget.maxLines, 3);
        expect(titleWidget.overflow, TextOverflow.visible);
        final appBarRect = tester.getRect(find.byType(AppBar));
        final titleRect = tester.getRect(title);
        expect(titleRect.top, greaterThanOrEqualTo(appBarRect.top - 2));
        expect(titleRect.bottom, lessThanOrEqualTo(appBarRect.bottom));
        expectEveryGlyphHasALoadedFont(
          tester,
          loadedFamilies: {'Cairo', 'MaterialIcons'},
        );
        await expectLater(
          find.byType(FingerprintLoginPage),
          matchesGoldenFile(
            'goldens/fingerprint_title_320_scale${textScale == 1.0 ? 10 : 20}.png',
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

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

  const other = SavedLoginAccount(userId: 'user-b', label: 'ops-admin');

  testWidgets('one other saved account is listed and removing it revokes the '
      'token on the server first', (tester) async {
    final store = _Store(others: [other]);
    final svc = _Service();
    await tester.pumpWidget(_app(store, service: svc));
    await tester.pumpAndSettle();
    expect(find.text('ops-admin'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(svc.revoked, ['tok-b']);
    expect(store.pending, isEmpty);
    expect(store.removed, ['user-b']);
    expect(find.text('ops-admin'), findsNothing);
  });

  testWidgets('offline removal queues the revoke and still removes', (
    tester,
  ) async {
    final store = _Store(others: [other]);
    await tester.pumpWidget(_app(store, service: _Service(revokeOk: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(store.pending, ['user-b|tok-b']);
    expect(store.removed, ['user-b']);
  });

  testWidgets('a canceled fingerprint prompt removes nothing', (tester) async {
    final store = _Store(others: [other])
      ..unlockResult = const UnlockResult(UnlockStatus.canceled);
    final svc = _Service();
    await tester.pumpWidget(_app(store, service: svc));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(svc.revoked, isEmpty);
    expect(store.removed, isEmpty);
  });
}
