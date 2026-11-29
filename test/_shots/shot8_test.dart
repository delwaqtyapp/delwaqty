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
import 'package:delwaqty/features/customer/work_with_us/presentation/work_approval_popup.dart';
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
  for (final w in [360, 320]) {
  for (final lang in ['ar', 'en']) {
  for (final kind in ['verified', 'activated']) {
    testWidgets('$kind $lang $w', (t) async {
      t.view.physicalSize = Size(w * 2.0, 1200);
      t.view.devicePixelRatio = 2;
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          builder: (c, ch) => RepaintBoundary(key: key, child: ch),
          theme: AppTheme.lightTheme(arabicFirstText: true),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(lang),
          home: Builder(builder: (c) => Scaffold(body: Center(child: ElevatedButton(
            onPressed: () => kind == 'verified' ? showVerifiedCelebration(c, 'driver') : showActivatedCelebration(c),
            child: const Text('go'))))),
        ),
      );
      await t.tap(find.text('go'));
      await t.pump(const Duration(milliseconds: 400));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await t.pump(const Duration(milliseconds: 700));
      await t.pumpAndSettle();
      debugPrint('DLG ${find.byType(Dialog).evaluate().length}');
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        File('/tmp/w/shots/cel_${kind}_$lang$w.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
    });
  }}}
}
