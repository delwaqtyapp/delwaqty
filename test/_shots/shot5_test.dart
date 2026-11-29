import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/login_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _N extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}


void main() {
  setUpAll(() async {
    final l = FontLoader('Cairo');
    for (final w in [300, 400, 500, 600, 700, 800, 900]) {
      l.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Cairo-$w.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await l.load();
    final m = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File(
              '/tmp/w/fl/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf',
            ).readAsBytesSync(),
          ),
        ),
      );
    await m.load();
    for (final fam in [
      'Ahem',
      'Roboto',
      '.SF UI Display',
      '.AppleSystemUIFont',
    ]) {
      final r = FontLoader(fam)
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/Cairo-600.ttf').readAsBytesSync(),
            ),
          ),
        );
      await r.load();
    }
  });
  for (final lang in ['ar', 'en']) {
    testWidgets('login $lang', (t) async {
      t.view.physicalSize = const Size(720, 1500);
      t.view.devicePixelRatio = 2;
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      final store = BiometricAuthStore(const FlutterSecureStorage());
      await store.saveCredentials(userId: 'u1', identifier: '01001112233', password: 'x');
      await store.saveCredentials(userId: 'u2', identifier: 'sayed.m', password: 'x');
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = SharedPreferencesService(await SharedPreferences.getInstance());
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [
            authStateProvider.overrideWith(_N.new),
            biometricAuthStoreProvider.overrideWithValue(store),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme(arabicFirstText: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale(lang),
            home: const LoginPage(),
          ),
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.people_alt_rounded));
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        File('/tmp/w/shots/login_$lang.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
    });
  }
}
