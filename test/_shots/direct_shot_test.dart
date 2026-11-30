import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_direct_methods_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_direct_dues_page.dart';

import '../direct_payments_widgets_test.dart' show directTestApp;

void main() {
  for (final page in ['methods', 'dues']) {
    for (final locale in ['ar', 'en']) {
      for (final dark in [false, true]) {
        testWidgets('$page $locale $dark', (t) async {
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
          t.view.physicalSize = const Size(640, 2400);
          t.view.devicePixelRatio = 2;
          final api = DirectPaymentsApi(
            call: (name, params) async =>
                name == 'merchant_list_payment_methods'
                ? {
                    'ok': true,
                    'direct_enabled': false,
                    'methods': [
                      {
                        'id': 'test',
                        'kind': 'instapay',
                        'payee_masked': '•••XXX',
                        'label': null,
                      },
                    ],
                  }
                : {
                    'ok': true,
                    'dues': [
                      {
                        'order_id': 'test',
                        'order_ref': 'TEST',
                        'amount': 20,
                        'currency': 'EGP',
                        'status': 'open',
                        'due_at': '2026-12-01T00:00:00+02:00',
                      },
                    ],
                  },
          );
          final key = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: key,
              child: directTestApp(
                page == 'methods'
                    ? const MerchantDirectMethodsPage(merchantId: 'test')
                    : const MerchantDirectDuesPage(merchantId: 'test'),
                api,
                locale: locale,
                dark: dark,
                scale: 2,
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          await t.runAsync(() async {
            final img =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            final data = await img.toByteData(format: ui.ImageByteFormat.png);
            File('/tmp/direct_${page}_${locale}_${dark ? 'dark' : 'light'}.png')
                .writeAsBytesSync(data!.buffer.asUint8List());
          });
          await t.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
