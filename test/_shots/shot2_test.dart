import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/welcome/presentation/pages/welcome_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';

class _N extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

Future<void> shot(
  WidgetTester t,
  Widget page,
  String name,
  Duration wait,
) async {
  final key = GlobalKey();
  t.view.physicalSize = const Size(1080, 2200);
  t.view.devicePixelRatio = 2.75;
  await t.pumpWidget(
    ProviderScope(
      overrides: [authStateProvider.overrideWith(_N.new)],
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: AppTheme.darkTheme(arabicFirstText: true),
          themeMode: ThemeMode.dark,
          darkTheme: AppTheme.darkTheme(arabicFirstText: true),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ar'),
          home: page,
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.runAsync(() async {
    final ctx = key.currentContext!;
    for (final a in [
      IntroAssets.logo,
      IntroAssets.background,
      'assets/logo app/logo.webp',
      'assets/auth/scene_1.webp',
      'assets/auth/scene_2.webp',
      'assets/auth/scene_3.webp',
      'assets/auth/logo_genie_wordmark_white.webp',
    ]) {
      try {
        await precacheImage(AssetImage(a), ctx);
      } catch (_) {}
    }
  });
  await t.pump(wait);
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
  });
  testWidgets('welcome dark', (t) async {
    for (final i in [0, 1, 2]) {
      AuthKit.debugPickScene(Brightness.dark, i);
      await shot(
        t,
        const WelcomePage(),
        'welcome_scene$i',
        const Duration(seconds: 3),
      );
    }
  });
  testWidgets(
    'welcome dark old',
    (t) => shot(
      t,
      const WelcomePage(),
      'welcome_dark_new',
      const Duration(seconds: 3),
    ),
  );
  testWidgets(
    'intro',
    (t) => shot(
      t,
      const DelwaIntroScene(),
      'intro_new',
      const Duration(milliseconds: 4300),
    ),
  );
}
