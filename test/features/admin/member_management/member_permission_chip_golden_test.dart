import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_drawer.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

/// Every permission chip state at 320 dp (text scale 1 and 2), EN/AR x
/// light/dark. Contrast is measured on the PAINTED pixels (fill sampled next
/// to the label, text taken as the pixel furthest from it inside the label
/// rect), not on theme colours, so a theme override cannot slip past.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Color _px(ByteData d, int w, int x, int y) {
  final i = (y * w + x) * 4;
  return Color.fromARGB(
    d.getUint8(i + 3),
    d.getUint8(i),
    d.getUint8(i + 1),
    d.getUint8(i + 2),
  );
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

  for (final scale in const [1.0, 2.0]) {
    for (final e in variants.entries) {
      testWidgets('chip states ${e.key} x$scale', (tester) async {
        setGoldenViewport(
          tester,
          size: const Size(640, 1500),
          devicePixelRatio: 2,
        );
        final ar = e.value.locale.languageCode == 'ar';
        ThemeData cairo(ThemeData b) => b.copyWith(
          chipTheme: b.chipTheme.copyWith(
            labelStyle: b.chipTheme.labelStyle?.copyWith(fontFamily: 'Cairo'),
          ),
        );
        final lbl = ar ? 'عرض الطلبات' : 'View orders';
        final long = ar ? 'إدارة المشرفين والصلاحيات' : 'Admin Management';
        Widget row(String t, MemberPermissionChip c, {double? maxW}) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t,
                style: const TextStyle(fontSize: 10, fontFamily: 'Cairo'),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxW ?? 288),
                child: Wrap(children: [c]),
              ),
            ],
          ),
        );
        final rows = <(String, MemberPermissionChip)>[
          (
            'ungranted enabled',
            MemberPermissionChip(
              label: lbl,
              isGranted: false,
              enabled: true,
              onToggle: () {},
            ),
          ),
          (
            'ungranted disabled',
            MemberPermissionChip(label: lbl, isGranted: false, enabled: false),
          ),
          (
            'granted enabled',
            MemberPermissionChip(
              label: lbl,
              isGranted: true,
              enabled: true,
              onToggle: () {},
            ),
          ),
          (
            'granted disabled (change in flight)',
            MemberPermissionChip(label: lbl, isGranted: true, enabled: false),
          ),
          (
            'granted busy (revoking)',
            MemberPermissionChip(
              label: lbl,
              isGranted: true,
              enabled: false,
              isBusy: true,
            ),
          ),
          (
            'long label, ungranted',
            MemberPermissionChip(label: long, isGranted: false, enabled: true),
          ),
          (
            'long label, granted',
            MemberPermissionChip(label: long, isGranted: true, enabled: true),
          ),
          (
            'long label in a 190 dp column (wraps at text scale 2)',
            MemberPermissionChip(label: long, isGranted: false, enabled: true),
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: e.value.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: cairo(AppTheme.lightTheme(fontFamily: 'Cairo')),
            darkTheme: cairo(AppTheme.darkTheme(fontFamily: 'Cairo')),
            themeMode: e.value.dark ? ThemeMode.dark : ThemeMode.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: RepaintBoundary(
                  key: const ValueKey('capture'),
                  child: Material(
                    child: SizedBox(
                      width: 320,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < rows.length; i++)
                            row(
                              rows[i].$1,
                              rows[i].$2,
                              maxW: i == 7 ? 190 : null,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);

        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('capture')),
        );
        final origin = boundary.localToGlobal(Offset.zero);
        late ui.Image img1;
        late ByteData px;
        await tester.runAsync(() async {
          img1 = await boundary.toImage(pixelRatio: 1);
          px = (await img1.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final img2 = await boundary.toImage(pixelRatio: 2);
          final d = await img2.toByteData(format: ui.ImageByteFormat.png);
          Directory('test/_shots').createSync(recursive: true);
          File('test/_shots/chip_${e.key}_x${scale.toInt()}.png')
              .writeAsBytesSync(d!.buffer.asUint8List());
        });

        // Contrast on painted pixels for every chip.
        final chips = find.byType(MemberPermissionChip);
        for (var i = 0; i < rows.length; i++) {
          final chip = chips.at(i);
          final w = rows[i].$2;
          final labelRect = tester.getRect(
            find.descendant(of: chip, matching: find.text(w.label)),
          );
          final chipRect = tester.getRect(
            find.descendant(of: chip, matching: find.byType(FilterChip)),
          );
          final fill = _px(
            px,
            img1.width,
            (chipRect.left - origin.dx + 7).round(),
            (chipRect.center.dy - origin.dy).round(),
          );
          // The label never spills out of its chip (vertically or sideways).
          expect(labelRect.top, greaterThanOrEqualTo(chipRect.top - 0.5));
          expect(labelRect.bottom, lessThanOrEqualTo(chipRect.bottom + 0.5));
          expect(labelRect.left, greaterThanOrEqualTo(chipRect.left - 0.5));
          expect(labelRect.right, lessThanOrEqualTo(chipRect.right + 0.5));
          var best = 0.0;
          final x0 = (labelRect.left - origin.dx).floor();
          final x1 = (labelRect.right - origin.dx).ceil();
          final y0 = (labelRect.top - origin.dy).floor();
          final y1 = (labelRect.bottom - origin.dy).ceil();
          for (var y = y0; y < y1; y++) {
            for (var x = x0; x < x1; x++) {
              final c = _px(px, img1.width, x, y);
              final k = _contrast(c, fill);
              if (k > best) best = k;
            }
          }
          expect(
            best,
            greaterThanOrEqualTo(4.5),
            reason: '${rows[i].$1} ${e.key} x$scale painted contrast',
          );
        }

        // Long labels wrap (no ellipsis/clip) and stay inside 320 dp.
        // The 190 dp column forces a wrap: more than one line, nothing clipped.
        final narrow = find.descendant(
          of: chips.at(7),
          matching: find.text(long),
        );
        final nr = tester.getRect(narrow);
        final cr = tester.getRect(
          find.descendant(of: chips.at(7), matching: find.byType(FilterChip)),
        );
        expect(cr.width, lessThanOrEqualTo(190));
        if (scale == 2.0 && !ar) {
          expect(nr.height, greaterThan(17 * scale * 1.5), reason: 'wraps');
        }
        expect(nr.left, greaterThanOrEqualTo(cr.left));
        expect(nr.right, lessThanOrEqualTo(cr.right));
        for (final i in [5, 6]) {
          final chip = chips.at(i);
          final textRect = tester.getRect(
            find.descendant(of: chip, matching: find.text(long)),
          );
          expect(textRect.right - origin.dx, lessThanOrEqualTo(320));
        }

        await expectLater(
          find.byKey(const ValueKey('capture')),
          matchesGoldenFile(
            'goldens/member_permission_chip_${e.key}_x${scale.toInt()}.png',
          ),
        );
      });
    }
  }

  testWidgets('busy chip spinner actually animates', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MemberPermissionChip(
            label: 'x',
            isGranted: true,
            enabled: false,
            isBusy: true,
          ),
        ),
      ),
    );
    final spinner = find.byType(CircularProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue);
    final before = tester.binding.hasScheduledFrame;
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.hasRunningAnimations, isTrue);
    expect(before, isTrue);
    // Value is null => indeterminate => the framework repeats the animation.
    expect(tester.widget<CircularProgressIndicator>(spinner).value, isNull);
  });

  testWidgets('screen readers: no tap action on a disabled chip', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              MemberPermissionChip(
                key: const ValueKey('on'),
                label: 'Orders',
                isGranted: true,
                enabled: true,
                onToggle: () => taps++,
              ),
              const MemberPermissionChip(
                key: ValueKey('off'),
                label: 'Sanctions',
                isGranted: false,
                enabled: false,
              ),
            ],
          ),
        ),
      ),
    );
    final on = tester.getSemantics(find.bySemanticsLabel('Orders'));
    final off = tester.getSemantics(find.bySemanticsLabel('Sanctions'));
    expect(on.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(on.getSemanticsData().hasFlag(SemanticsFlag.isSelected), isTrue);
    expect(on.getSemanticsData().label, 'Orders');
    expect(off.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    expect(off.getSemanticsData().hasFlag(SemanticsFlag.isEnabled), isFalse);
    expect(off.getSemanticsData().label, 'Sanctions');
    tester.binding.pipelineOwner.semanticsOwner!.performAction(
      on.id,
      SemanticsAction.tap,
    );
    expect(taps, 1);
    handle.dispose();
  });
}
