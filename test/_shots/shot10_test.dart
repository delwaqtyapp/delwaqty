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

import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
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
    testWidgets('scenes $lang $w', (t) async {
      t.view.physicalSize = Size(w * 2.0, 3000);
      t.view.devicePixelRatio = 2;
      final key = GlobalKey();
      final items = [
        (GenieKind.emptyCart, Icons.shopping_cart_outlined, 'السلة فارغة', 'Cart is empty'),
        (GenieKind.emptyFavorites, Icons.favorite_border, 'لا مفضلات', 'No favorites'),
        (GenieKind.error, Icons.error_outline, 'حدث خطأ', 'Something went wrong'),
        (GenieKind.noInternet, Icons.wifi_off_rounded, 'لا يوجد إنترنت', 'No internet'),
      ];
      await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
        theme: AppTheme.lightTheme(arabicFirstText: true),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(lang),
        home: Scaffold(body: Column(children: [
          for (final i in items) SizedBox(height: 300, child: AppEmptyState(icon: i.$2, art: i.$1, title: lang == 'ar' ? i.$3 : i.$4, message: lang == 'ar' ? 'رسالة توضيحية قصيرة' : 'A short helpful message', actionLabel: lang == 'ar' ? 'إعادة المحاولة' : 'Retry', onAction: () {})),
          const SizedBox(height: 120, child: Center(child: GenieLoader(kind: GenieKind.loaderBox))),
          SizedBox(height: 120, child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: const [GenieArt(kind: GenieKind.captainOnline, size: 56), GenieArt(kind: GenieKind.captainOffline, size: 56), GenieArt(kind: GenieKind.verifyPending, size: 56)])),
        ])),
      )));
      await t.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds: 600)); });
      await t.pump(const Duration(milliseconds: 500));
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        File('/tmp/w/shots/scenes_$lang$w.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
    });
  }}
  testWidgets('catalog', (t) async {
    t.view.physicalSize = const Size(1200, 1400);
    t.view.devicePixelRatio = 1;
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(home: Scaffold(backgroundColor: Colors.white, body: Wrap(children: [for (final k in GenieKind.values) SizedBox(width: 150, height: 150, child: GenieArt(kind: k, size: 140))])))));
    await t.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds: 800)); });
    await t.pump(const Duration(milliseconds: 500));
    await t.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 1);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      File('/tmp/w/shots/catalog.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  });
}
