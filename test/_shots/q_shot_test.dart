import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/driver/presentation/widgets/daily_target_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      for (final sc in ['a']) {
        testWidgets('nn $sc $loc $dark', (tester) async {
          Future<void> font(String fam, List<String> paths) async {
            final f = FontLoader(fam);
            for (final p in paths) {
              f.addFont(
                Future.value(ByteData.sublistView(File(p).readAsBytesSync())),
              );
            }
            await f.load();
          }

          await font('Cairo', [
            'assets/fonts/Cairo-400.ttf',
            'assets/fonts/Cairo-700.ttf',
          ]);
          await font('MaterialIcons', [
            '/tmp/w/fl/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ]);
          tester.view.physicalSize = const Size(320 * 2, 400 * 2);
          tester.view.devicePixelRatio = 2;
          final key = GlobalKey();
          Widget card(double? target, double earned) => ProviderScope(
            overrides: [
              todayEarningsProvider.overrideWith((ref, id) async => earned),
              dailyTargetProvider.overrideWith((ref, id) async => target),
            ],
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: DailyTargetCard(driverId: 'd'),
            ),
          );
          tester.view.physicalSize = const Size(320 * 2, 900 * 2);
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: Locale(loc),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                theme: ThemeData(
                  fontFamily: 'Cairo',
                  colorSchemeSeed: const Color(0xFF5B3DF0),
                  brightness: dark ? Brightness.dark : Brightness.light,
                ),
                builder: (c, ch) => MediaQuery(
                  data: MediaQuery.of(c)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: ch!,
                ),
                home: Scaffold(
                  body: SafeArea(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          card(null, 120),
                          card(500, 180),
                          card(300, 340),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull);
          await tester.runAsync(() async {
            final b =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 2);
            final d = await img.toByteData(format: ui.ImageByteFormat.png);
            File('/tmp/q_${loc}_${dark ? 'dark' : 'light'}.png')
                .writeAsBytesSync(d!.buffer.asUint8List());
          });
        });
      }
    }
  }
}
