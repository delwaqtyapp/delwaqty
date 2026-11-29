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
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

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
  const tag = String.fromEnvironment('TAG');
  const saved = bool.fromEnvironment('SAVED');
  const popup = bool.fromEnvironment('POPUP');
  for (final w in [360, 320]) {
  for (final lang in ['ar', 'en']) {
    testWidgets('login $lang $w', (t) async {
      t.view.physicalSize = Size(w * 2.0, 1500);
      t.view.devicePixelRatio = 2;
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      final store = BiometricAuthStore(const FlutterSecureStorage());
      if (saved) {
        await store.saveCredentials(userId: 'u1', identifier: '01001112233', password: 'x');
      }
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
      final rects = [
        for (final f in [find.byType(TextFormField), find.byType(AuthGradientButton), find.text('Forgot Password?'), find.byIcon(Icons.fingerprint_rounded)])
          for (final e in f.evaluate()) t.getRect(find.byWidget(e.widget)).toString()
      ];
      File('/tmp/w/shots/rect_${tag}_$lang$w.txt').writeAsStringSync(rects.join('\n')); // RECT
      if (popup) {
        await t.tap(find.byIcon(Icons.people_alt_rounded));
        await t.pumpAndSettle();
      }
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        File('/tmp/w/shots/lg_${tag}_$lang$w.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
    });
  }
  }
}
