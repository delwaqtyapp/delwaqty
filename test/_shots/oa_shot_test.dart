import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/order.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/order_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/orders_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _Repo implements OrderRepository {
  @override
  Future<List<Order>> getOrders({
    int? limit,
    int? offset,
    OrderStatus? status,
  }) async => [
    Order(
      id: 'a1',
      merchantId: 'm',
      merchantName: 'مطعم الأمل',
      subtotal: 120,
      total: 135,
      deliveryFee: 15,
      status: OrderStatus.delivered,
      createdAt: DateTime(2026, 11, 29, 20),
    ),
    Order(
      id: 'a2',
      merchantId: 'm',
      merchantName: 'Al Amal Grill',
      subtotal: 80,
      total: 95,
      deliveryFee: 15,
      status: OrderStatus.cancelled,
      createdAt: DateTime(2026, 11, 28, 14),
    ),
    Order(
      id: 'a3',
      merchantId: 'm',
      merchantName: 'سوبر ماركت النور',
      subtotal: 60,
      total: 75,
      deliveryFee: 15,
      status: OrderStatus.preparing,
      createdAt: DateTime(2026, 11, 30, 12),
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      testWidgets('oa $loc $dark', (tester) async {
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
        tester.view.physicalSize = const Size(320 * 2, 1500 * 2);
        tester.view.devicePixelRatio = 2;
        FlutterError.onError = (d) => debugPrint(d.toString());
        final key = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [orderRepositoryProvider.overrideWithValue(_Repo())],
            child: RepaintBoundary(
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
                home: const OrdersPage(),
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
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final d = await img.toByteData(format: ui.ImageByteFormat.png);
          File('/tmp/oa_${loc}_${dark ? 'dark' : 'light'}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
