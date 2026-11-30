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
import 'package:delwaqty/features/admin/presentation/pages/admin_financial_center.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_home_hero.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    for (final w in [390.0, 320.0]) {
      testWidgets('fin $loc $w', (tester) async {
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
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              revenueBreakdownProvider.overrideWith(
                (ref) async => const RevenueOverview(
                  totalGmv: 12840.5,
                  refundCount: 3,
                  commission3pct: 385.2,
                  totalCommission: 640,
                ),
              ),
              revenueOverviewProvider.overrideWith(
                (ref, arg) async => const RevenueOverview(
                  totalGmv: 12840.5,
                  refundCount: 3,
                  commission3pct: 385.2,
                  totalCommission: 640,
                ),
              ),
              adminIsOwnerProvider.overrideWith((ref) async => true),
              commissionSummaryProvider.overrideWith(
                (ref) async => const CommissionSummary(
                  totalCommission: 640,
                  pendingCommission: 120,
                  fulfilledCommission: 520,
                  activeRules: [
                    CommissionRule(
                      entityType: 'account_type',
                      entityKey: 'merchant',
                      rate: 3,
                    ),
                    CommissionRule(
                      entityType: 'account',
                      entityKey: 'uuid-hidden',
                      rate: 1.25,
                    ),
                    CommissionRule(
                      entityType: 'account_type',
                      entityKey: 'driver',
                      rate: 4.5,
                    ),
                  ],
                ),
              ),
              adminPendingTopupCountProvider.overrideWith((ref) async => 4),
            ],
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
                child: const AdminFinancialCenter(),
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
          File('/tmp/fin_${loc}_${w.toInt()}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
      });
    }
  }
}
