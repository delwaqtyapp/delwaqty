import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/quick_rating_gate.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      for (final drv in [false, true]) {
        testWidgets('qr $loc $dark $drv', (tester) async {
          SharedPreferences.setMockInitialValues({});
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
          tester.view.physicalSize = const Size(320 * 2, 640 * 2);
          tester.view.devicePixelRatio = 2;
          final key = GlobalKey();
          final order = Order(
            id: 'o1',
            merchantId: 'm',
            merchantName: loc == 'ar' ? 'مطعم الأمل' : 'Al Amal Restaurant',
            subtotal: 10,
            status: OrderStatus.delivered,
            createdAt: DateTime.now(),
            deliveredAt: DateTime.now(),
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                unratedOrderProvider.overrideWith((ref) async => order),
                orderDeliveryRideProvider.overrideWith(
                  (ref, id) => Stream.value(
                    OrderDeliveryRide(
                      id: 'r',
                      status: 'completed',
                      driverId: drv ? 'd' : null,
                    ),
                  ),
                ),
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
                  home: const Scaffold(body: QuickRatingGate()),
                ),
              ),
            ),
          );
          for (var i = 0; i < 6; i++) {
            await tester.runAsync(
              () => Future.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump(const Duration(milliseconds: 200));
          }
          expect(tester.takeException(), isNull);
          await tester.tap(
            find.byTooltip(loc == 'ar' ? '4 من 5 نجوم' : '4 of 5 stars').first,
          );
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(seconds: 1));
          await tester.runAsync(() async {
            final b =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 2);
            final d = await img.toByteData(format: ui.ImageByteFormat.png);
            File(
              '/downloads/qr_${loc}_${dark ? 'dark' : 'light'}_${drv ? 'driver' : 'store'}.png',
            ).writeAsBytesSync(d!.buffer.asUint8List());
          });
        });
      }
    }
  }
}
