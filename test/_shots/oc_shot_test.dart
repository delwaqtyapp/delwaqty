import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/order_chat_text.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/widgets/order_chat_actions.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/order_chat_buttons.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      for (final sc in ['buttons', 'banner', 'rate', 'complain', 'close']) {
        testWidgets('oc $sc $loc $dark', (tester) async {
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
            merchantName: 'x',
            subtotal: 10,
            status: OrderStatus.confirmed,
            createdAt: DateTime.now(),
          );
          Widget body(BuildContext c) {
            final l = AppLocalizations.of(c);
            final cs = Theme.of(c).colorScheme;
            switch (sc) {
              case 'buttons':
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: OrderChatButtons(order: order),
                );
              case 'banner':
                return Column(
                  children: [
                    for (final r in [
                      'delivered_and_rated',
                      'auto_no_rating',
                      'merchant',
                    ])
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: cs.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.lock_outline_rounded,
                                color: cs.onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  orderChatClosedText(l, r),
                                  style: TextStyle(color: cs.onErrorContainer),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              case 'close':
                return Center(
                  child: AlertDialog(
                    title: Text(l.closeChatConfirmTitle),
                    content: Text(l.orderChatCloseConfirm),
                    actions: [
                      TextButton(onPressed: () {}, child: Text(l.cancel)),
                      FilledButton(onPressed: () {}, child: Text(l.close)),
                    ],
                  ),
                );
              default:
                return const OrderChatCustomerActions(roomId: 'r');
            }
          }

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                orderDeliveryRideProvider.overrideWith(
                  (ref, id) => Stream.value(
                    const OrderDeliveryRide(
                      id: 'r',
                      status: 'inTrip',
                      driverId: 'd',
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
                  home: Scaffold(
                    body: Builder(builder: (c) => SafeArea(child: body(c))),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          if (sc == 'rate') {
            await tester.tap(find.byKey(const ValueKey('orderChatRate')));
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
            print('SHEET ${find.byType(BottomSheet).evaluate().length}');
          }
          if (sc == 'complain') {
            await tester.tap(find.byKey(const ValueKey('orderChatComplain')));
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
          }
          expect(tester.takeException(), isNull);
          await tester.runAsync(() async {
            final b =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 2);
            final d = await img.toByteData(format: ui.ImageByteFormat.png);
            File('/tmp/oc_${sc}_${loc}_${dark ? 'dark' : 'light'}.png')
                .writeAsBytesSync(d!.buffer.asUint8List());
          });
        });
      }
    }
  }
}
