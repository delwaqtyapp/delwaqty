import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/open_order_chat.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      for (final sc in ['merchant', 'driver']) {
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
          Widget body(BuildContext c) {
            final l = AppLocalizations.of(c);
            if (sc == 'merchant') {
              return Card(
                margin: const EdgeInsets.all(12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.callCustomer),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          IconButton(
                            tooltip: l.callCustomer,
                            icon: const Icon(Icons.phone_outlined, size: 20),
                            onPressed: () {},
                          ),
                          IconButton(
                            tooltip: l.whatsappCustomer,
                            icon: const Icon(
                              Icons.chat_bubble_outline,
                              size: 20,
                            ),
                            onPressed: () {},
                          ),
                          const OrderChatIconButton(
                            orderId: 'o',
                            delivery: false,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.green.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(l.cancel),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }
            return const Padding(
              padding: EdgeInsets.all(16),
              child: DriverOrderChatButton(rideId: 'r', rideStatus: 'inTrip'),
            );
          }

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                rideOrderIdProvider.overrideWith((ref, id) async => 'o'),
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
                  home: Scaffold(
                    body: Builder(builder: (c) => SafeArea(child: body(c))),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          await tester.runAsync(() async {
            final b =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 2);
            final d = await img.toByteData(format: ui.ImageByteFormat.png);
            File('/tmp/nn_${sc}_${loc}_${dark ? 'dark' : 'light'}.png')
                .writeAsBytesSync(d!.buffer.asUint8List());
          });
        });
      }
    }
  }
}
