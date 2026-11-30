import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/commerce_discovery_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements MerchantRepository {}

Merchant _m(String id, String name, {required bool open}) => Merchant(
  id: id,
  name: name,
  type: MerchantType.restaurant,
  latitude: 0,
  longitude: 0,
  isOpenNow: open,
  createdAt: DateTime(2024),
);

void main() {
  for (final loc in ['ar', 'en']) {
    for (final dark in [false, true]) {
      for (final on in [false, true]) {
        testWidgets('p $loc $dark $on', (tester) async {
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
          tester.view.physicalSize = const Size(640, 2600);
          tester.view.devicePixelRatio = 2;
          final repo = _Repo();
          final open = _m('1', 'OpenShop', open: true);
          final closed = _m('2', 'ClosedShop', open: false);
          when(() => repo.getMerchants())
              .thenAnswer((_) async => [open, closed]);
          when(() => repo.getFeaturedMerchants())
              .thenAnswer((_) async => [open]);
          final router = GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, __) => const CommerceDiscoveryPage(),
              ),
            ],
          );
          final key = GlobalKey();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
              child: RepaintBoundary(
                key: key,
                child: MaterialApp.router(
                  routerConfig: router,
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
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          if (on) {
            await tester.ensureVisible(
              find.byKey(const Key('openNowFilterChip')),
            );
            await tester.tap(find.byKey(const Key('openNowFilterChip')));
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
          }
          await tester.runAsync(() async {
            final b =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 1);
            final d = await img.toByteData(format: ui.ImageByteFormat.png);
            File(
              '/tmp/p_${loc}_${dark ? 'dark' : 'light'}_${on ? 'on' : 'off'}.png',
            ).writeAsBytesSync(d!.buffer.asUint8List());
          });
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 10));
        });
      }
    }
  }
}
