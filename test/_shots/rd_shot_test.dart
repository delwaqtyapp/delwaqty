import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/radar/data/radar_api.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_drilldown_page.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_page.dart';
import 'package:delwaqty/features/admin/radar/presentation/radar_rules_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

RadarSignal sig(
  String k,
  num v,
  RadarLevel l,
  RadarClass c,
  String w,
  String en,
  String ar, {
  num? trend,
  num a = 1,
  num r = 3,
}) => RadarSignal(
  key: k,
  value: v,
  unit: '',
  level: l,
  amber: a,
  red: r,
  trend: trend,
  radarClass: c,
  where: w,
  actionEn: en,
  actionAr: ar,
);

void main() {
  final red = RadarOverview(
    overall: RadarLevel.red,
    signals: [
      sig(
        'order_pending_unconfirmed',
        4,
        RadarLevel.red,
        RadarClass.ops,
        'orders / merchant confirm',
        'Call the merchant or ask him to confirm the order.',
        'اتصل بالتاجر أو اطلب منه تأكيد الطلب.',
      ),
      sig(
        'push_failed',
        12,
        RadarLevel.amber,
        RadarClass.code,
        'notifications / push',
        'Push notifications fail: check the push provider setup and tokens.',
        'فشل إشعارات الدفع: راجع إعداد مزود الإشعارات.',
        trend: 7,
        a: 5,
        r: 20,
      ),
      sig(
        'otp_lockouts',
        0,
        RadarLevel.green,
        RadarClass.ux,
        'login / verify_otp',
        'x',
        'y',
        trend: 0,
        a: 3,
        r: 10,
      ),
      sig(
        'payment_failed',
        0,
        RadarLevel.green,
        RadarClass.code,
        'checkout / payment',
        'x',
        'y',
        trend: 0,
      ),
    ],
  );
  const green = RadarOverview(overall: RadarLevel.green, signals: []);
  const rows = [
    RadarRow({
      'ref': '188c307f',
      'status': 'pending',
      'age_minutes': 42,
      'merchant_name': 'مطعم الأمل',
      'customer_first_name': 'سارة',
      'phone_tail': '891',
    }),
    RadarRow({
      'ref': 'bb210b95',
      'status': 'pending',
      'age_minutes': 14372,
      'merchant_name': 'Al Amal Grill',
      'customer_first_name': 'Sara',
      'phone_tail': '123',
    }),
  ];
  const rules = [
    RadarRuleItem(
      key: 'order_pending_unconfirmed',
      amber: 1,
      red: 3,
      thresholdEnabled: true,
      radarClass: RadarClass.ops,
      actionEn: 'Call the merchant',
      actionAr: 'اتصل بالتاجر',
      where: 'orders',
      ruleEnabled: true,
      unit: 'orders',
    ),
    RadarRuleItem(
      key: 'push_failed',
      amber: 5,
      red: 20,
      thresholdEnabled: true,
      radarClass: RadarClass.code,
      actionEn: 'Check push',
      actionAr: 'راجع الإشعارات',
      where: 'push',
      ruleEnabled: true,
      unit: 'pushes',
    ),
  ];
  final screens = <String, Widget Function()>{
    'overview_red': () => const RadarPage(),
    'overview_green': () => const RadarPage(),
    'drill': () =>
        const RadarDrilldownPage(signal: 'order_pending_unconfirmed'),
    'rules': () => const RadarRulesPage(),
  };
  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      for (final name in screens.keys) {
        testWidgets('rd $name $loc $dark', (tester) async {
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
          tester.view.physicalSize = const Size(320 * 2, 1100 * 2);
          tester.view.devicePixelRatio = 2;
          final key = GlobalKey();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                adminIsOwnerProvider.overrideWith((ref) async => true),
                radarOverviewProvider.overrideWith(
                  (ref) async => name == 'overview_green' ? green : red,
                ),
                radarDrilldownProvider.overrideWith((ref, s) async => rows),
                radarRulesProvider.overrideWith((ref) async => rules),
              ],
              child: RepaintBoundary(
                key: key,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  locale: Locale(loc),
                  supportedLocales: AppLocalizations.supportedLocales,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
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
                  home: screens[name]!(),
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
            File('/tmp/rd_${name}_${loc}_${dark ? 'dark' : 'light'}.png')
                .writeAsBytesSync(d!.buffer.asUint8List());
          });
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
