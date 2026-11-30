import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/login_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/customer/profile/presentation/widgets/login_security_section.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';

List<SavedLoginAccount> _accts = const [];

class _Store extends SavedSessionStore {
  @override
  Future<List<SavedLoginAccount>> accounts() async => _accts;
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> isSaved(String userId) async => true;
  @override
  Future<UnlockResult> unlock(
    String userId, {
    required String promptMessage,
    String? cancelText,
  }) async => const UnlockResult(UnlockStatus.canceled);
  @override
  Future<Map<String, String>> pendingRevokes() async => {};
}

class _Svc extends SavedSessionService {
  @override
  bool get needsPassword => false;
  @override
  String? get currentRefreshToken => 'rt';
  @override
  String? get currentName => null;
  @override
  bool get currentIsGoogle => false;
}

class _N extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _Auth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
  void go() => state = AuthState.authenticated(
    user: User(
      id: 'u1',
      email: 'a@b.com',
      fullName: 'A',
      userType: UserType.customer,
      createdAt: DateTime(2024),
    ),
  );
}

void main() {
  const scenarios = ['card', 'sheet', 'remove', 'profile'];
  for (final sc in scenarios)
    for (final loc in ['ar', 'en']) {
      testWidgets('login-sm $sc $loc', (tester) async {
        _accts = switch (sc) {
          'card' => const [
            SavedLoginAccount(
              userId: 'a',
              label: 'elmasry',
              name: 'السيد محمد',
            ),
          ],
          'google' => const [
            SavedLoginAccount(
              userId: 'a',
              label: 'said@gmail.com',
              name: 'Said Mohamed',
              needsSignIn: true,
              google: true,
            ),
          ],
          'sheet' => const [
            SavedLoginAccount(
              userId: 'a',
              label: 'elmasry',
              name: 'السيد محمد',
            ),
            SavedLoginAccount(
              userId: 'b',
              label: 'said@gmail.com',
              name: 'Said Mohamed',
              google: true,
            ),
            SavedLoginAccount(
              userId: 'c',
              label: '01065872071',
              needsSignIn: true,
            ),
          ],
          _ => const [],
        };
        if (sc == 'remove')
          _accts = const [
            SavedLoginAccount(
              userId: 'a',
              label: 'elmasry',
              name: 'السيد محمد',
            ),
          ];
        FlutterSecureStorage.setMockInitialValues(<String, String>{});
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final fl = FontLoader('Cairo')
          ..addFont(
            Future.value(
              ByteData.sublistView(
                File('assets/fonts/Cairo-400.ttf').readAsBytesSync(),
              ),
            ),
          )
          ..addFont(
            Future.value(
              ByteData.sublistView(
                File('assets/fonts/Cairo-700.ttf').readAsBytesSync(),
              ),
            ),
          );
        await fl.load();
        final mi = FontLoader('MaterialIcons')
          ..addFont(
            Future.value(
              ByteData.sublistView(
                File(
                  '/tmp/w/fl/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                ).readAsBytesSync(),
              ),
            ),
          );
        await mi.load();
        tester.view.physicalSize = Size(640, sc == 'sheet' ? 1700 : 1400);
        tester.view.devicePixelRatio = 2;
        final key = GlobalKey();
        final prefs = SharedPreferencesService(
          await SharedPreferences.getInstance(),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateProvider.overrideWith(sc == 'save' ? _Auth.new : _N.new),
              if (sc == 'save')
                savedSessionServiceProvider.overrideWithValue(_Svc()),
              sharedPreferencesProvider.overrideWithValue(prefs),
              savedSessionStoreProvider.overrideWithValue(_Store()),
              appFlavorProvider.overrideWithValue(AppFlavor.customer),
            ],
            child: MaterialApp(
              locale: Locale(loc),
              theme: ThemeData(
                fontFamily: 'Cairo',
                colorSchemeSeed: const Color(0xFF5B3DF0),
              ),
              builder: (c, child) => RepaintBoundary(
                key: key,
                child: MediaQuery(
                  data: MediaQuery.of(c)
                      .copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
              ),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: const [Locale('en'), Locale('ar')],
              home: sc == 'profile'
                  ? const Scaffold(
                      body: SingleChildScrollView(
                        child: LoginSecuritySection(userId: 'a'),
                      ),
                    )
                  : const LoginPage(),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
        await tester.pump(const Duration(seconds: 1));
        if (sc == 'save') {
          final c = ProviderScope.containerOf(
            tester.element(find.byType(LoginPage)),
          );
          (c.read(authStateProvider.notifier) as _Auth).go();
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
        }
        if (sc == 'remove') {
          await tester.tap(find.byIcon(Icons.more_vert_rounded));
          await tester.pumpAndSettle();
          await tester.tap(find.byType(PopupMenuItem<String>));
          await tester.pumpAndSettle();
          debugPrint('DIALOGS ${find.byType(AlertDialog).evaluate().length}');
        }
        if (sc == 'sheet') {
          await tester.tap(find.byIcon(Icons.swap_horiz_rounded));
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
        }
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 1);
          final d = await img.toByteData(format: ui.ImageByteFormat.png);
          File('/tmp/sm_${sc}_$loc.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
      });
    }
}
