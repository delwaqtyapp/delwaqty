import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_approval_popup.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _R implements WorkRequestRepository {
  @override
  Future<WorkRequest?> latest() async => const WorkRequest(
    id: 'z',
    accountType: 'driver',
    service: 'car',
    displayName: 'x',
    status: 'rejected',
    rejectionReason: 'صورة البطاقة غير واضحة',
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> snap(WidgetTester t, GlobalKey key, String name) async {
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
  for (final lang in ['ar', 'en', 'ar320', 'en320']) {
    testWidgets('celebration $lang', (t) async {
      final key = GlobalKey();
      if (lang.endsWith('320')) {
        t.view.physicalSize = const Size(640, 1400);
        t.view.devicePixelRatio = 2;
      } else {
        t.view.physicalSize = const Size(990, 1900);
        t.view.devicePixelRatio = 2.75;
      }
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: AppTheme.lightTheme(arabicFirstText: true),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale(lang.substring(0, 2)),
            home: Builder(
              builder: (c) => Scaffold(
                backgroundColor: const Color(0xFFB9ACC0),
                body: Center(
                  child: TextButton(
                    onPressed: () => showWorkApprovedDialog(
                      c,
                      const WorkRequest(
                        id: 'a',
                        accountType: 'driver',
                        service: 'x',
                        displayName: 'x',
                        status: 'approved',
                      ),
                    ),
                    child: const Text('go'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/egypt/delwaqty_genie_flex.webp'),
          key.currentContext!,
        );
      });
      await t.runAsync(() async {
        for (final a in ['glow', 'confetti', 'ribbon', 'check_badge']) {
          await precacheImage(
            AssetImage('assets/celebration/$a.webp'),
            key.currentContext!,
          );
        }
      });
      await t.tap(find.text('go'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 700));
      await snap(t, key, 'celebration_$lang');
      await t.pumpAndSettle();
    });
  }
}
