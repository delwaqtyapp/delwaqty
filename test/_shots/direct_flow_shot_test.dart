import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_order_card.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_direct_orders_page.dart';

import '../direct_payments_widgets_test.dart' show directTestApp;

void main() {
  for (final scene in [
    'customer',
    'pay',
    'merchant',
    'driver',
    'refund',
    'fee',
    'confirm',
    'offers',
  ]) {
    for (final locale in ['ar', 'en']) {
      for (final dark in [false, true]) {
        testWidgets('$scene $locale $dark', (t) async {
          for (final entry in {
            'Cairo': [
              'assets/fonts/Cairo-400.ttf',
              'assets/fonts/Cairo-700.ttf',
            ],
            'MaterialIcons': [
              '/tmp/w/fl/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ],
          }.entries) {
            final f = FontLoader(entry.key);
            for (final p in entry.value) {
              f.addFont(
                Future.value(ByteData.sublistView(File(p).readAsBytesSync())),
              );
            }
            await f.load();
          }
          t.view.physicalSize = const Size(640, 2600);
          t.view.devicePixelRatio = 2;
          final api = DirectPaymentsApi(
            call: (name, params) async {
              if (name == 'driver_direct_orders')
                return {
                  'ok': true,
                  'orders': [
                    {'order_id': 'test'},
                  ],
                };
              if (name == 'direct_payment_payee')
                return {
                  'ok': true,
                  'kind': 'instapay',
                  'payee': 'PAYEE_PLACEHOLDER',
                  'total': 120,
                  'delivery_fee': 25,
                };
              return {
                'ok': true,
                'direct': true,
                'state': scene == 'pay'
                    ? 'awaiting_payment'
                    : (scene == 'merchant' || scene == 'confirm')
                    ? 'paid_marked'
                    : scene == 'refund'
                    ? 'cancelled'
                    : 'awaiting_quote',
                'quote_id': 'quote',
                'quote_total': 120,
                'agreed_total': 120,
                'refund_by_merchant': true,
                'server_now': DateTime.now().toUtc().toIso8601String(),
                'confirm_deadline': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 125))
                    .toIso8601String(),
                'open_quote': {
                  'fee': 25,
                  'status': (scene == 'driver' || scene == 'offers')
                      ? 'proposed'
                      : 'driver_accepted',
                  'expires_at': DateTime.now()
                      .toUtc()
                      .add(const Duration(minutes: 10))
                      .toIso8601String(),
                },
              };
            },
          );
          final key = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: key,
              child: directTestApp(
                Scaffold(
                  body: MediaQuery(
                    data: const MediaQueryData(
                      textScaler: TextScaler.linear(2),
                    ),
                    child: SingleChildScrollView(
                      child: SafeArea(
                        child: scene == 'offers'
                            ? const SizedBox(
                                height: 1200,
                                child: DriverDirectOrdersPage(),
                              )
                            : DirectOrderCard(
                                orderId: 'test',
                                actor:
                                    (scene == 'merchant' ||
                                        scene == 'fee' ||
                                        scene == 'confirm')
                                    ? DirectActor.merchant
                                    : (scene == 'driver' || scene == 'offers')
                                    ? DirectActor.driver
                                    : DirectActor.customer,
                              ),
                      ),
                    ),
                  ),
                ),
                api,
                locale: locale,
                dark: dark,
                scale: 2,
              ),
            ),
          );
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          if (scene == 'fee') {
            await t.tap(
              find.widgetWithText(
                OutlinedButton,
                locale == 'ar' ? 'اقتراح رسوم التوصيل' : 'Propose delivery fee',
              ),
            );
            await t.pumpAndSettle();
          }
          if (scene == 'confirm') {
            await t.tap(
              find.widgetWithText(
                FilledButton,
                locale == 'ar'
                    ? 'استلمت المبلغ بالكامل'
                    : 'I received the full amount',
              ),
            );
            await t.pumpAndSettle();
          }
          expect(t.takeException(), isNull);
          await t.runAsync(() async {
            final img =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            final data = await img.toByteData(format: ui.ImageByteFormat.png);
            File(
              '/tmp/direct_${scene}_${locale}_${dark ? 'dark' : 'light'}.png',
            ).writeAsBytesSync(data!.buffer.asUint8List());
          });
          await t.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
