import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:delwaqty/features/_shared/regions/presentation/pages/region_selection_page.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    for (final kind in ['empty', 'error']) {
      const w = 320.0;
      testWidgets('reg $kind $loc', (tester) async {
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
        tester.view.physicalSize = Size(w * 2, (w == 320 ? 3200 : 1900) * 2);
        tester.view.devicePixelRatio = 2;
        final key = GlobalKey();
        final ov0 = [
          currentUserRegionProvider.overrideWith((ref) async => null),
          governoratesProvider.overrideWith((ref) async => <Region>[]),
        ];
        final ov = kind == 'empty'
            ? [regionSearchProvider.overrideWith((ref, q) async => <Region>[])]
            : [
                regionSearchProvider.overrideWith(
                  (ref, q) async => throw StateError('x'),
                ),
              ];
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[...ov0, ...ov],
            child: MaterialApp(
              locale: Locale(loc),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: ThemeData(
                fontFamily: 'Cairo',
                colorSchemeSeed: const Color(0xFF5B3DF0),
              ),
              builder: (c, ch) => MediaQuery(
                data: MediaQuery.of(
                  c,
                ).copyWith(textScaler: TextScaler.linear(w == 320 ? 1.5 : 1.0)),
                child: ch!,
              ),
              home: RepaintBoundary(
                key: key,
                child: const RegionSelectionPage(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(find.byType(TextField), 'zz');
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 500)),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final d = await img.toByteData(format: ui.ImageByteFormat.png);
          File('/tmp/reg_${kind}_${loc}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
      });
    }
  }
}
