import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/login_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/register_page.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/forgot_password_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

bool gDark = false;
bool gEmail = false;

class _N extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

Future<void> shot(WidgetTester t, Widget page, String name, Locale loc) async {
  FlutterSecureStorage.setMockInitialValues(<String, String>{});
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = SharedPreferencesService(await SharedPreferences.getInstance());
  final key = GlobalKey();
  t.view.physicalSize = const Size(1080, 2200);
  t.view.devicePixelRatio = 2.75;
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        authStateProvider.overrideWith(_N.new),
        authMethodsProvider.overrideWith(
          (ref) async => AuthMethods(email: gEmail),
        ),
        biometricAuthStoreProvider.overrideWithValue(
          BiometricAuthStore(const FlutterSecureStorage()),
        ),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(
            fontFamily: 'Cairo',
            brightness: gDark ? Brightness.dark : Brightness.light,
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: loc,
          home: page,
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.runAsync(() async {
    final ctx = key.currentContext!;
    for (final a in [
      'auth_background',
      'logo_genie_wordmark',
      'logo_genie_wordmark_white',
      'scene_1',
      'scene_2',
      'scene_3',
      'scene_4',
      'scene_5',
      'scene_6',
      'light_nile',
      'light_dunes',
      'light_siwa',
      'light_rooftops',
      'light_lotus',
      'light_alex',
    ]) {
      await precacheImage(AssetImage('assets/auth/$a.webp'), ctx);
    }
    await precacheImage(
      const AssetImage('assets/branding/google_logo.png'),
      ctx,
    );
  });
  await t.pump(const Duration(milliseconds: 300));
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 800)));
  await t.pump(const Duration(seconds: 2));
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final d = await img.toByteData(format: ui.ImageByteFormat.png);
    File('/tmp/w/shots/$name.png').writeAsBytesSync(d!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    final l = FontLoader('Cairo');
    for (final w in [400, 600, 700, 800, 900]) {
      l.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Cairo-$w.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await l.load();
    final mi = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File(
              '/tmp/w/fl/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf',
            ).readAsBytesSync(),
          ),
        ),
      );
    await mi.load();
    Directory('/tmp/w/shots').createSync(recursive: true);
  });
  testWidgets('dark scenes', (t) async {
    gDark = true;
    for (var i = 0; i < 6; i++) {
      AuthKit.debugPickScene(Brightness.dark, i);
      await shot(t, const LoginPage(), 'ds_login_$i', const Locale('ar'));
    }
  });
  testWidgets('light scenes', (t) async {
    gDark = false;
    for (var i = 0; i < 7; i++) {
      AuthKit.debugPickScene(Brightness.light, i);
      await shot(t, const LoginPage(), 'ls_login_$i', const Locale('ar'));
    }
  });
  for (final dark in [true, false]) {
    final s = dark ? 'dark' : 'light';
    testWidgets('family $s', (t) async {
      gDark = dark;
      AuthKit.debugPickScene(Brightness.dark, dark ? 1 : 0);
      await shot(t, const LoginPage(), 'rs_login_$s', const Locale('ar'));
      await shot(t, const RegisterPage(), 'rs_register_$s', const Locale('ar'));
      await shot(
        t,
        const ForgotPasswordPage(),
        'rs_forgot_$s',
        const Locale('ar'),
      );
    });
  }
  for (final dark in [true, false]) {
    for (final loc in ['ar', 'en']) {
      testWidgets('closed $dark $loc', (t) async {
        gDark = dark;
        gEmail = false;
        AuthKit.debugPickScene(Brightness.dark, dark ? 1 : 0);
        await shot(
          t,
          const RegisterPage(),
          'closed_${dark ? "dark" : "light"}_$loc',
          Locale(loc),
        );
      });
    }
  }
}
