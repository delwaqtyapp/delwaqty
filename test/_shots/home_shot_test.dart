import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/domain/entities/platform_intelligence.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_home_hero.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    for (final w in [390.0, 320.0]) {
      testWidgets('shot $loc $w', (tester) async {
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
        tester.view.physicalSize = Size(w * 2, 760 * 2);
        tester.view.devicePixelRatio = 2;
        final key = GlobalKey();
        const kpi = PlatformKpiSummary(
          totalOrders: 4,
          cancelledOrders: 2,
          pendingOrders: 1,
          pendingVerification: 1,
          openComplaints: 1,
          totalGmv: 0,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              commissionSummaryProvider.overrideWith(
                (ref) async =>
                    const CommissionSummary(pendingCommission: 13.95),
              ),
              adminPendingTopupCountProvider.overrideWith((ref) async => 1),
            ],
            child: MaterialApp(
              locale: Locale(loc),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: ThemeData(
                fontFamily: 'Cairo',
                colorSchemeSeed: const Color(0xFF5B3DF0),
              ),
              home: Scaffold(
                backgroundColor: const Color(0xFFF6F5FC),
                body: RepaintBoundary(
                  key: key,
                  child: Container(
                    color: const Color(0xFFF6F5FC),
                    padding: const EdgeInsets.all(16),
                    child: ListView(
                      children: const [
                        AdminHomeHero(kpi: kpi),
                        SizedBox(height: 20),
                        AdminHomeQuickActions(kpi: kpi),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final d = await img.toByteData(format: ui.ImageByteFormat.png);
          File('/tmp/home_${loc}_${w.toInt()}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
      });
    }
  }
}
