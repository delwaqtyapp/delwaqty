import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/order_live_map_section.dart';
import 'package:delwaqty/features/customer/delivery/data/datasources/remote/delivery_trip_tracking_source.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/features/customer/ride/domain/entities/ride.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      const w = 320.0;
      testWidgets('ijk $loc $dark', (tester) async {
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
        tester.view.physicalSize = Size(w * 1.5, 1500 * 1.5);
        tester.view.devicePixelRatio = 1.5;
        final key = GlobalKey();
        final ride = Ride(
          id: 'r1',
          riderId: 'u',
          driverId: 'd',
          driverName: loc == 'ar' ? 'أحمد' : 'Ahmed',
          driverPhone: '+201000000000',
          pickupLatitude: 30.0,
          pickupLongitude: 31.0,
          pickupAddress: 'a',
          dropoffLatitude: 30.05,
          dropoffLongitude: 31.05,
          dropoffAddress: 'b',
          status: RideStatus.inTrip,
          estimatedMinutes: 12,
          driverLatitude: 30.02,
          driverLongitude: 31.02,
          createdAt: DateTime(2026),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              orderDeliveryRideProvider.overrideWith(
                (ref, id) => Stream.value(
                  const OrderDeliveryRide(
                    id: 'r1',
                    status: 'inTrip',
                    driverId: 'd',
                  ),
                ),
              ),
              deliveryTripStreamProvider.overrideWith(
                (ref, id) => Stream.value(ride),
              ),
            ],
            child: MaterialApp(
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
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: ch!,
              ),
              home: Scaffold(
                body: RepaintBoundary(
                  key: key,
                  child: Builder(
                    builder: (c) {
                      final l = AppLocalizations.of(c);
                      return ColoredBox(
                        color: dark ? const Color(0xFF121212) : Colors.white,
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            const OrderLiveMapSection(orderId: 'o1'),
                            TextField(
                              decoration: InputDecoration(
                                hintText: l.selectDeliveryAddress,
                                prefixIcon: const Icon(
                                  Icons.location_on_outlined,
                                ),
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                top: 6,
                                bottom: 16,
                              ),
                              child: Text(
                                l.checkoutPinHint,
                                style: Theme.of(c).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(c)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ),
                            TextField(
                              maxLength: 200,
                              maxLines: 2,
                              minLines: 1,
                              decoration: InputDecoration(
                                labelText: l.specialInstructions,
                                hintText: l.specialInstructionsHint,
                                prefixIcon: const Icon(
                                  Icons.sticky_note_2_outlined,
                                ),
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(child: Text(l.estimatedDelivery)),
                                const SizedBox(width: 8),
                                Text(l.estimatedDeliveryTime(35)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(child: Text(l.phoneNumber)),
                                const SizedBox(width: 8),
                                const Text('\u2066+201000000000\u2069'),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 1.5);
          final d = await img.toByteData(format: ui.ImageByteFormat.png);
          File('/tmp/ijk_${loc}_${dark ? 'dark' : 'light'}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });
      });
    }
  }
}
