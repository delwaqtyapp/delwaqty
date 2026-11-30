import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _G extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

Future<void> _fonts() async {
  Future<void> ld(String fam, List<String> fs) async {
    final f = FontLoader(fam);
    for (final p in fs) {
      f.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
    }
    await f.load();
  }

  await ld('Cairo', [
    'assets/fonts/Cairo-400.ttf',
    'assets/fonts/Cairo-700.ttf',
  ]);
  await ld('MaterialIcons', [
    '/tmp/w/fl/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
}

class S {
  final String name, loc;
  final bool dark, doubtful, long;
  final List<String> taps;
  final double scale;
  S(
    this.name,
    this.loc,
    this.dark,
    this.doubtful,
    this.long, [
    this.taps = const [],
    this.scale = 1.5,
  ]);
}

void main() {
  final ss = [
    S('c1_ar_light', 'ar', false, false, false),
    S('c2_ar_dark', 'ar', true, false, false),
    S('c3_en_light', 'en', false, false, false),
    S('c4_ar_longname', 'ar', false, false, true),
    S('s1_search_ar', 'ar', false, false, false, ['search']),
    S('s2_search_en', 'en', false, false, false, ['search']),
    S('l1_loc_ar', 'ar', false, false, false, ['chip']),
    S('l2_loc_ar_dark', 'ar', true, false, false, ['chip']),
    S('k1_card_ar_light', 'ar', false, true, false),
    S('k2_card_ar_dark', 'ar', true, true, false),
    S('k3_card_en_light', 'en', false, true, false),
    S('k4_yes_ar_light', 'ar', false, true, false, ['yes']),
    S('k5_yes_ar_dark', 'ar', true, true, false, ['yes']),
    S('k6_card_in_loc_ar', 'ar', false, true, false, ['chip']),
    S('p1_panel_long_ar_15', 'ar', false, true, true, ['chip']),
    S('p2_panel_long_en_15', 'en', false, true, true, ['chip']),
    S('p3_panel_long_ar_20', 'ar', true, true, true, ['chip'], 2.0),
    S('p4_panel_long_en_20', 'en', false, true, true, ['chip'], 2.0),
    S('p5_collapsed_ar_20', 'ar', false, false, false, [], 2.0),
    S('p6_collapsed_en_20', 'en', true, false, false, [], 2.0),
  ];
  for (final s in ss) {
    testWidgets(s.name, (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(_fonts);
      tester.view.physicalSize = const Size(320 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      final ar = s.loc == 'ar';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(_G.new),
            homeAreaProvider.overrideWith((ref) async {
              final done = await ref.watch(homeConfirmDoneProvider.future);
              return HomeArea(
                regionId: 'r1',
                nameAr: s.long
                    ? 'منشية الشيخ عبد الرحمن البحرية الجديدة'
                    : 'كفر سعد',
                nameEn: s.long
                    ? 'Manshiyat El-Sheikh Abdel Rahman'
                    : 'Kafr Saad',
                markazAr: 'مركز كفر سعد',
                markazEn: 'Kafr Saad',
                governorateAr: 'دمياط',
                governorateEn: 'Damietta',
                doubtful: s.doubtful && !done,
              );
            }),
          ],
          child: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 900),
              textScaler: TextScaler.linear(s.scale),
            ),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: Locale(s.loc),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: s.dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
              home: Scaffold(
                body: RepaintBoundary(
                  key: key,
                  child: Builder(
                    builder: (c) => ColoredBox(
                      color: Theme.of(c).scaffoldBackgroundColor,
                      child: Column(
                        children: [
                          const HomeTopArea(),
                          Expanded(
                            child: Builder(
                              builder: (c) => Container(
                                color: Theme.of(c).scaffoldBackgroundColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      for (final t in s.taps) {
        final f = t == 'search'
            ? find.text(ar ? 'دوّر' : 'Search')
            : t == 'chip'
            ? find
                  .text(
                    s.long
                        ? (ar
                              ? 'منشية الشيخ عبد الرحمن البحرية الجديدة'
                              : 'Manshiyat El-Sheikh Abdel Rahman')
                        : (ar ? 'كفر سعد' : 'Kafr Saad'),
                  )
                  .first
            : find.text(ar ? 'نعم' : 'Yes');
        await tester.tap(f.first);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 120));
        }
      }
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        File('/tmp/shots/${s.name}.png')
            .writeAsBytesSync(d!.buffer.asUint8List());
      });
      expect(tester.takeException(), isNull);
    });
  }
}
