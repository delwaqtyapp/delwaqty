import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_drawer.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

/// Renders every permission chip state at 320 dp, scale 2 device pixels,
/// EN/AR x light/dark, and asserts the disabled label contrast.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  final variants = <String, ({Locale locale, bool dark})>{
    'en_light': (locale: const Locale('en'), dark: false),
    'en_dark': (locale: const Locale('en'), dark: true),
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  for (final e in variants.entries) {
    testWidgets('chip states ${e.key}', (tester) async {
      setGoldenViewport(
        tester,
        size: const Size(640, 900),
        devicePixelRatio: 2,
      );
      final ar = e.value.locale.languageCode == 'ar';
      ThemeData cairo(ThemeData b) => b.copyWith(
        chipTheme: b.chipTheme.copyWith(
          labelStyle: b.chipTheme.labelStyle?.copyWith(fontFamily: 'Cairo'),
        ),
      );
      Widget row(String t, MemberPermissionChip c) => Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t, style: const TextStyle(fontSize: 10, fontFamily: 'Cairo')),
            c,
          ],
        ),
      );
      final lbl = ar ? 'عرض الطلبات' : 'View orders';
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: e.value.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: cairo(AppTheme.lightTheme(fontFamily: 'Cairo')),
          darkTheme: cairo(AppTheme.darkTheme(fontFamily: 'Cairo')),
          themeMode: e.value.dark ? ThemeMode.dark : ThemeMode.light,
          home: Scaffold(
            body: RepaintBoundary(
              key: const ValueKey('capture'),
              child: Material(
                child: SizedBox(
                  width: 320,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      row(
                        'ungranted enabled',
                        MemberPermissionChip(
                          label: lbl,
                          isGranted: false,
                          enabled: true,
                          onToggle: () {},
                        ),
                      ),
                      row(
                        'ungranted disabled',
                        MemberPermissionChip(
                          label: lbl,
                          isGranted: false,
                          enabled: false,
                        ),
                      ),
                      row(
                        'granted enabled',
                        MemberPermissionChip(
                          label: lbl,
                          isGranted: true,
                          enabled: true,
                          onToggle: () {},
                        ),
                      ),
                      row(
                        'granted disabled (change in flight)',
                        MemberPermissionChip(
                          label: lbl,
                          isGranted: true,
                          enabled: false,
                        ),
                      ),
                      row(
                        'granted busy (revoking)',
                        MemberPermissionChip(
                          label: lbl,
                          isGranted: true,
                          enabled: false,
                          isBusy: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      // Scale-2 review shot (scratch dir is gitignored).
      await tester.runAsync(() async {
        final b = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('capture')),
        );
        final img = await b.toImage(pixelRatio: 2);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory('test/_shots').createSync(recursive: true);
        File('test/_shots/chip_${e.key}.png')
            .writeAsBytesSync(d!.buffer.asUint8List());
      });
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/member_permission_chip_${e.key}.png'),
      );
      // Contrast of the disabled label against its own fill.
      final cs = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
      final fill = cs.onSurface.withValues(alpha: e.value.dark ? 0.16 : 0.08);
      final bg = Color.alphaBlend(fill, cs.surface);
      final label = Color.alphaBlend(cs.onSurface.withValues(alpha: 0.78), bg);
      expect(_contrast(label, bg), greaterThanOrEqualTo(4.5));
      // Granted-but-disabled label (onPrimary on the muted primary fill).
      final gfill = Color.alphaBlend(
        cs.primary.withValues(alpha: e.value.dark ? 0.6 : 0.88),
        cs.surface,
      );
      expect(
        _contrast(memberChipOnColor(gfill), gfill),
        greaterThanOrEqualTo(4.5),
      );
      final solid = memberChipGrantedFill(cs.primary, e.value.dark);
      expect(
        _contrast(memberChipOnColor(solid), solid),
        greaterThanOrEqualTo(4.5),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
