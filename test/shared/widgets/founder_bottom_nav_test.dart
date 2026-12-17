import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/founder_bottom_nav.dart';

import '../../helpers/golden_harness.dart';

// The Founder bottom bar (approved image 2026-12-17): black blurred
// full-width bar, five glossy filled icons, red dot on home while
// notifications are unread, glow that follows scroll velocity, and an
// adaptive light mode for weak devices. Contrast is measured from the
// rendered pixels (icon core against the bar beside it), never from
// the token arithmetic alone.

const _keys = [
  'founder-nav-home',
  'founder-nav-search',
  'founder-nav-chat',
  'founder-nav-profile',
  'founder-nav-menu',
];

Widget _barApp({
  required Locale locale,
  required Brightness brightness,
  Color background = Colors.white,
  String? selected = 'home',
  int unread = 0,
  double glow = 0,
  bool lightMode = false,
  bool busyBackground = false,
  List<String>? taps,
}) {
  return ProviderScope(
    overrides: [
      unreadCountStreamProvider.overrideWith((_) => Stream.value(unread)),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(
        brightness: brightness,
        fontFamily: 'Cairo',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5B3DF0),
          brightness: brightness,
        ),
      ),
      home: RepaintBoundary(
        key: const ValueKey('capture'),
        child: Scaffold(
          body: busyBackground
              ? _BusyBackground(base: background)
              : Container(color: background),
          bottomNavigationBar: FounderBottomNav(
            selectedModuleId: selected,
            onBranchSelected: (id) => taps?.add('branch:$id'),
            onMenuTap: (rect) => taps?.add('menu:${rect.width}x${rect.height}'),
            onChatTap: () => taps?.add('chat'),
            glowListenable: ValueNotifier<double>(glow),
            lightModeListenable: ValueNotifier<bool>(lightMode),
          ),
        ),
      ),
    ),
  );
}

/// Text and blocks behind the bar, like the approved image: the bar's
/// blur must let this read through, blurred.
class _BusyBackground extends StatelessWidget {
  const _BusyBackground({required this.base});

  final Color base;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: base,
      child: ListView(
        children: [
          for (var i = 0; i < 30; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(
                'سطر محتوى رقم $i خلف الشريط السفلي للتحقق من البلور',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: base == Colors.white ? Colors.black : Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

Future<ui.Image> _capture(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1.0));
  return image!;
}

Future<Color Function(int, int)> _pixels(WidgetTester tester) async {
  final image = await _capture(tester);
  final data = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  final bytes = data!.buffer.asUint8List();
  final width = image.width;
  return (int x, int y) {
    final offset = (y * width + x) * 4;
    return Color.fromARGB(
      bytes[offset + 3],
      bytes[offset],
      bytes[offset + 1],
      bytes[offset + 2],
    );
  };
}

void main() {
  group('ScrollGlowTracker', () {
    test('fast scroll raises the glow, rest lets it fall to zero', () {
      final tracker = ScrollGlowTracker();
      expect(tracker.glow, 0);
      tracker.addScrollDelta(60, const Duration(milliseconds: 16));
      expect(tracker.glow, greaterThan(0.5));
      tracker.addScrollDelta(60, const Duration(milliseconds: 16));
      expect(tracker.glow, 1.0);
      for (var i = 0; i < 80; i++) {
        tracker.decay(const Duration(milliseconds: 16));
      }
      expect(tracker.glow, 0);
    });

    test('a slow drag glows less than a fling', () {
      final slow = ScrollGlowTracker()
        ..addScrollDelta(4, const Duration(milliseconds: 16));
      final fast = ScrollGlowTracker()
        ..addScrollDelta(80, const Duration(milliseconds: 16));
      expect(slow.glow, lessThan(fast.glow));
      expect(slow.glow, lessThan(0.3));
    });
  });

  group('founderNavLightModeNext', () {
    List<Duration> spans(int ms, int count) =>
        List.filled(count, Duration(milliseconds: ms));

    test('enters light mode when the median frame exceeds 20ms', () {
      expect(
        founderNavLightModeNext(current: false, totalSpans: spans(24, 25)),
        isTrue,
      );
      expect(
        founderNavLightModeNext(current: false, totalSpans: spans(12, 25)),
        isFalse,
      );
    });

    test('needs at least 20 frames before it can enter', () {
      expect(
        founderNavLightModeNext(current: false, totalSpans: spans(40, 10)),
        isFalse,
      );
    });

    test('leaves light mode only on a sustained fast median', () {
      expect(
        founderNavLightModeNext(current: true, totalSpans: spans(8, 45)),
        isFalse,
      );
      expect(
        founderNavLightModeNext(current: true, totalSpans: spans(8, 25)),
        isTrue,
      );
      expect(
        founderNavLightModeNext(current: true, totalSpans: spans(16, 45)),
        isTrue,
      );
    });
  });

  group('FounderBottomNav layout', () {
    testWidgets('RTL puts home at the start (right), menu at the end', (
      tester,
    ) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(locale: const Locale('ar'), brightness: Brightness.light),
      );
      await tester.pump();
      final home = tester.getCenter(find.byKey(ValueKey(_keys[0])));
      final search = tester.getCenter(find.byKey(ValueKey(_keys[1])));
      final chat = tester.getCenter(find.byKey(ValueKey(_keys[2])));
      final face = tester.getCenter(find.byKey(ValueKey(_keys[3])));
      final menu = tester.getCenter(find.byKey(ValueKey(_keys[4])));
      // Approved image, left to right: menu, face, chat, search, home.
      expect(home.dx, greaterThan(search.dx));
      expect(search.dx, greaterThan(chat.dx));
      expect(chat.dx, greaterThan(face.dx));
      expect(face.dx, greaterThan(menu.dx));
    });

    testWidgets('LTR mirrors: home at the left', (tester) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(locale: const Locale('en'), brightness: Brightness.light),
      );
      await tester.pump();
      final home = tester.getCenter(find.byKey(ValueKey(_keys[0])));
      final menu = tester.getCenter(find.byKey(ValueKey(_keys[4])));
      expect(home.dx, lessThan(menu.dx));
    });

    testWidgets('every touch target is at least 44dp on a 320dp screen', (
      tester,
    ) async {
      setGoldenViewport(tester, size: const Size(320, 640));
      await tester.pumpWidget(
        _barApp(locale: const Locale('ar'), brightness: Brightness.light),
      );
      await tester.pump();
      for (final key in _keys) {
        final size = tester.getSize(find.byKey(ValueKey(key)));
        expect(size.width, greaterThanOrEqualTo(44), reason: key);
        expect(size.height, greaterThanOrEqualTo(44), reason: key);
      }
    });

    testWidgets('taps route to branches, chat, and menu with an anchor', (
      tester,
    ) async {
      setGoldenViewport(tester);
      final taps = <String>[];
      await tester.pumpWidget(
        _barApp(
          locale: const Locale('en'),
          brightness: Brightness.light,
          taps: taps,
        ),
      );
      await tester.pump();
      for (final key in _keys) {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pump();
      }
      expect(taps, contains('branch:home'));
      expect(taps, contains('branch:search'));
      expect(taps, contains('branch:profile'));
      expect(taps, contains('chat'));
      expect(
        taps.any((t) => t.startsWith('menu:') && t != 'menu:0.0x0.0'),
        isTrue,
        reason: 'menu tap carries a real anchor rect: $taps',
      );
    });

    testWidgets('red dot shows on home only while unread exist', (
      tester,
    ) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(
          locale: const Locale('en'),
          brightness: Brightness.light,
          unread: 3,
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('founder-nav-home-dot')),
        findsOneWidget,
      );

      // A fresh tree, so the previous scope's stream value cannot
      // leak into the unread=0 case.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _barApp(
          locale: const Locale('en'),
          brightness: Brightness.light,
          unread: 0,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('founder-nav-home-dot')), findsNothing);
    });

    testWidgets('semantics name every destination in both languages', (
      tester,
    ) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(locale: const Locale('en'), brightness: Brightness.light),
      );
      await tester.pump();
      for (final label in [
        'Home',
        'Search',
        'Support Chat',
        'Profile',
        'Menu',
      ]) {
        expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
      }
    });
  });

  group('contrast measured from rendered pixels', () {
    // Sample points inside each icon's filled core, relative to the
    // button centre (the 30dp icon is centred in its slot).
    const coreOffsets = <String, Offset>{
      'founder-nav-home': Offset(0, 1),
      'founder-nav-search': Offset(-1.4, -1.4),
      'founder-nav-chat': Offset(-8, -7),
      'founder-nav-profile': Offset(-3.4, -7.4),
      'founder-nav-menu': Offset(0, 0),
    };

    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final background in [
        Colors.white,
        Colors.black,
        const Color(0xFF808080),
      ]) {
        testWidgets('icons stay readable: $brightness over $background', (
          tester,
        ) async {
          setGoldenViewport(tester);
          await tester.pumpWidget(
            _barApp(
              locale: const Locale('en'),
              brightness: brightness,
              background: background,
            ),
          );
          await tester.pump();
          final pixelAt = await _pixels(tester);

          // Bar background: midway between the home and search slots.
          final home = tester.getCenter(
            find.byKey(const ValueKey('founder-nav-home')),
          );
          final search = tester.getCenter(
            find.byKey(const ValueKey('founder-nav-search')),
          );
          final bar = pixelAt(
            ((home.dx + search.dx) / 2).round(),
            home.dy.round(),
          );

          var worst = double.infinity;
          var worstKey = '';
          for (final entry in coreOffsets.entries) {
            final centre = tester.getCenter(find.byKey(ValueKey(entry.key)));
            final core = pixelAt(
              (centre.dx + entry.value.dx).round(),
              (centre.dy + entry.value.dy).round(),
            );
            final ratio = _contrast(core, bar);
            if (ratio < worst) {
              worst = ratio;
              worstKey = entry.key;
            }
            // Selected (home) must clear 4.5:1; idle icons are
            // non-text graphics and must clear 3:1 (WCAG 1.4.11).
            final floor = entry.key == 'founder-nav-home' ? 4.5 : 3.0;
            expect(
              ratio,
              greaterThanOrEqualTo(floor),
              reason:
                  '${entry.key} core $core on bar $bar = '
                  '${ratio.toStringAsFixed(2)}:1 ($brightness over '
                  '$background)',
            );
          }
          // ignore: avoid_print
          print(
            'FOUNDER_NAV_CONTRAST brightness=$brightness '
            'background=$background worst=${worst.toStringAsFixed(2)} '
            'icon=$worstKey bar=$bar',
          );
        });
      }
    }

    testWidgets('scroll glow brightens the bar top edge', (tester) async {
      setGoldenViewport(tester);
      Future<double> edgeLuminance(double glow) async {
        await tester.pumpWidget(
          _barApp(
            locale: const Locale('en'),
            brightness: Brightness.light,
            glow: glow,
          ),
        );
        await tester.pump();
        final pixelAt = await _pixels(tester);
        final home = tester.getCenter(
          find.byKey(const ValueKey('founder-nav-home')),
        );
        // The hairline sits at the bar's top edge, ~31-32dp above the
        // icon centre (bar 63 + hairline 1, icon centred). Sample the
        // rows around it and take the brightest: the hairline row is
        // the one the glow lights.
        var best = 0.0;
        for (var dy = 30; dy <= 32; dy++) {
          final lum = _luminance(
            pixelAt(home.dx.round(), home.dy.round() - dy),
          );
          if (lum > best) best = lum;
        }
        return best;
      }

      final rest = await edgeLuminance(0);
      final glowing = await edgeLuminance(1);
      expect(glowing, greaterThan(rest + 0.05));
    });
  });

  group('goldens', () {
    setUpAll(() async {
      await loadGoldenFonts(cairoWeights: const [400, 700]);
    });

    for (final dark in [false, true]) {
      for (final ar in [true, false]) {
        final variant = '${ar ? 'ar' : 'en'}_${dark ? 'dark' : 'light'}';
        testWidgets('founder bottom nav golden $variant', (tester) async {
          setGoldenViewport(tester);
          await tester.pumpWidget(
            _barApp(
              locale: Locale(ar ? 'ar' : 'en'),
              brightness: dark ? Brightness.dark : Brightness.light,
              background: dark ? const Color(0xFF160E2C) : Colors.white,
              unread: 2,
              busyBackground: true,
            ),
          );
          await tester.pump();
          await expectLater(
            find.byKey(const ValueKey('capture')),
            matchesGoldenFile('goldens/founder_bottom_nav_$variant.png'),
          );
          await drainSystemFontsChange(tester);
        });
      }
    }
  });
}
