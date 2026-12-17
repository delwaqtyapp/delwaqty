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

// The Founder bottom bar (approved image 2026-12-17, ChatGPT 15-point
// fix list, round-2 deepening): rgba(0,0,0,0.90) bar, 22px backdrop
// blur behind it (the
// list's 110% saturation dropped: Flutter has no colour-matrix
// backdrop filter and a saturation overlay measured hue-dependent),
// no top hairline, 69dp tall with icon centres
// 30dp from the top at x 47/122/195/268/344 (390dp), five flat filled
// icons (menu 20x17, face 20x22, chat/search/home 20x20) with real
// cutouts (chat lines, home door), a 6dp #F04468 dot physically at
// left:-3/top:-3 of the home icon box while notifications are unread,
// scroll glow as faint icon halos only, and an adaptive light mode
// for weak devices. Geometry and contrast are measured from the
// rendered pixels and the laid-out boxes, never from token arithmetic
// alone.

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
  bool checkerboardBackground = false,
  bool richTextBackground = false,
  List<Color>? richPalette,
  bool richCards = false,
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
          // The real shell extends the body behind the bar, so the
          // golden scene does too: content must read through the blur.
          extendBody: true,
          body: richTextBackground
              ? const _RichTextBackground()
              : checkerboardBackground
              ? const _CheckerboardBackground()
              : richCards
              ? const _RichCardsBackground()
              : richPalette != null
              ? _RichBackground(palette: richPalette)
              : busyBackground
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

/// A 6px black/white checkerboard behind the bar: the busiest
/// possible backdrop, with a hard edge every 6px in both directions.
/// A working backdrop blur (sigma 22, or 8 in light mode) diffuses
/// it to a uniform wash; sharp transmission keeps every cell edge.
/// Font-independent, unlike the text scene, so the edge count is
/// deterministic.
class _CheckerboardBackground extends StatelessWidget {
  const _CheckerboardBackground();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.expand(
      child: CustomPaint(painter: _CheckerboardPainter()),
    );
  }
}

class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 6.0;
    final black = Paint()..color = Colors.black;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (var y = 0; y < size.height / cell; y++) {
      for (var x = 0; x < size.width / cell; x++) {
        if ((x + y) % 2 == 0) {
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), black);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Saturated vertical bands of uneven width: rich, font-independent
/// content whose blurred wash must still vary across the bar. Two
/// palettes (dark-rich, light-rich) give the round-2 pixel test two
/// different backdrops to correlate against.
class _RichBackground extends StatelessWidget {
  const _RichBackground({required this.palette});

  final List<Color> palette;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(child: CustomPaint(painter: _RichPainter(palette)));
  }
}

class _RichPainter extends CustomPainter {
  const _RichPainter(this.palette);

  final List<Color> palette;

  @override
  void paint(Canvas canvas, Size size) {
    const widths = [70.0, 45.0, 90.0, 55.0, 80.0, 50.0];
    var x = 0.0;
    var i = 0;
    while (x < size.width) {
      final w = widths[i % widths.length];
      canvas.drawRect(
        Rect.fromLTWH(x, 0, w, size.height),
        Paint()..color = palette[i % palette.length],
      );
      x += w;
      i++;
    }
  }

  @override
  bool shouldRepaint(covariant _RichPainter oldDelegate) =>
      oldDelegate.palette != palette;
}

/// Rich scrolled content for the round-2 scroll golden: coloured
/// cards with image blocks and text bars, scrolled so cards cross
/// the bar's strip and must read through it blurred. Deterministic
/// (no fonts, no images), tall enough to extend well behind the bar.
class _RichCardsBackground extends StatelessWidget {
  const _RichCardsBackground();

  static const _cardColors = [
    Color(0xFFFF8A65),
    Color(0xFF4FC3F7),
    Color(0xFFAED581),
    Color(0xFFFFD54F),
    Color(0xFFBA68C8),
    Color(0xFF4DB6AC),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: ListView.builder(
        controller: ScrollController(initialScrollOffset: 195),
        itemCount: 12,
        itemBuilder: (context, i) {
          final color = _cardColors[i % _cardColors.length];
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Container(
              height: 118,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE3E0F5)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 118,
                    height: 118,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 14,
                          width: 150,
                          decoration: BoxDecoration(
                            color: const Color(0xFF2A2440),
                            borderRadius: BorderRadius.circular(7),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          height: 10,
                          width: 200,
                          decoration: BoxDecoration(
                            color: const Color(0xFFB9B3D9),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 10,
                          width: 110,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Rich neutral text scene for the round-3 pixel test: a near-black
/// page carrying a white article panel whose text lines cross the
/// bar's strip, plus a bold white text line on the dark page inside
/// the strip. Fully neutral colours (channel spread 0) so the bar's
/// own tint neutrality is what the spread assertion measures.
/// Geometry at 390x844 (bar top 775): the panel spans x 80-310,
/// y 660-870, so every sampled strip row (barTop+2 .. barTop+63)
/// sits at least 32px inside the panel vertically -- broad bright
/// regions are what a sigma-22 blur transmits (glyph strokes alone
/// blur to almost nothing, and glyphs near the strip rows drag the
/// blurred peaks down, so the panel's text block ends above the
/// strip and only one short line crosses it) -- while the dark
/// page beside the panel holds the strip mean in the reference
/// band.
class _RichTextBackground extends StatelessWidget {
  const _RichTextBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0A0A0A),
      child: Stack(
        children: [
          Positioned(
            left: 80,
            right: 80,
            top: 660,
            height: 210,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'عنوان المقال الرئيسي هنا',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: Colors.black,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'سطر نصي غني يعبر منطقة الشريط السفلي للتحقق من انتقال البلور',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.black,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Positioned(
            left: 96,
            top: 804,
            child: Text(
              'سطر يعبر الشريط',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Colors.black,
              ),
            ),
          ),
          const Positioned(
            left: 16,
            top: 824,
            child: Text(
              'نص أبيض عريض يعبر الشريط',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Colors.white,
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

/// Centre of an icon's painted box. The menu paint carries the menu
/// anchor GlobalKey instead of a ValueKey, so it is found inside its
/// button.
Offset _iconCenter(WidgetTester tester, String name) {
  if (name == 'menu') {
    return tester.getCenter(
      find.descendant(
        of: find.byKey(const ValueKey('founder-nav-menu')),
        matching: find.byType(CustomPaint),
      ),
    );
  }
  return tester.getCenter(find.byKey(ValueKey('founder-nav-icon-$name')));
}

Size _iconSize(WidgetTester tester, String name) {
  if (name == 'menu') {
    return tester.getSize(
      find.descendant(
        of: find.byKey(const ValueKey('founder-nav-menu')),
        matching: find.byType(CustomPaint),
      ),
    );
  }
  return tester.getSize(find.byKey(ValueKey('founder-nav-icon-$name')));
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

    testWidgets('red dot is 6dp at physical left:-3/top:-3 of the home '
        'icon box in both directions', (tester) async {
      // Fix list points 12-13: 6dp #F04468, physically left:-3/top:-3
      // of the home icon box, not touching the house. The dot centre
      // therefore lands on the icon box's top-left corner in RTL and
      // LTR alike (no directional mirroring).
      for (final locale in [const Locale('ar'), const Locale('en')]) {
        setGoldenViewport(tester);
        await tester.pumpWidget(
          _barApp(locale: locale, brightness: Brightness.light, unread: 2),
        );
        await tester.pump();
        final dotSize = tester.getSize(
          find.byKey(const ValueKey('founder-nav-home-dot')),
        );
        expect(dotSize.width, closeTo(6, 1), reason: '$locale dot width');
        expect(dotSize.height, closeTo(6, 1), reason: '$locale dot height');
        final dot = tester.getCenter(
          find.byKey(const ValueKey('founder-nav-home-dot')),
        );
        final iconTopLeft = tester.getTopLeft(
          find.byKey(const ValueKey('founder-nav-icon-home')),
        );
        expect(dot.dx, closeTo(iconTopLeft.dx, 1.5), reason: '$locale dot x');
        expect(dot.dy, closeTo(iconTopLeft.dy, 1.5), reason: '$locale dot y');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('bar is 69dp tall, icon centres 30dp from the top, at '
        'x 47/122/195/268/344 on a 390dp screen', (tester) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(locale: const Locale('en'), brightness: Brightness.light),
      );
      await tester.pump();
      final barSize = tester.getSize(find.byType(FounderBottomNav));
      expect(barSize.height, closeTo(69, 0.5));
      final barTop = tester.getTopLeft(find.byType(FounderBottomNav)).dy;

      const expectedX = [47.0, 122.0, 195.0, 268.0, 344.0];
      final centres = [
        for (final name in ['home', 'search', 'chat', 'face', 'menu'])
          _iconCenter(tester, name),
      ]..sort((a, b) => a.dx.compareTo(b.dx));
      for (var i = 0; i < 5; i++) {
        expect(
          centres[i].dx,
          closeTo(expectedX[i], 2),
          reason: 'icon centre $i at ${centres[i].dx}',
        );
        expect(
          centres[i].dy - barTop,
          closeTo(30, 1),
          reason: 'icon centre $i y at ${centres[i].dy - barTop}',
        );
      }

      // Fix list point 6: per-icon display sizes.
      expect(_iconSize(tester, 'menu'), const Size(20, 17));
      expect(_iconSize(tester, 'face'), const Size(20, 22));
      expect(_iconSize(tester, 'chat'), const Size(20, 20));
      expect(_iconSize(tester, 'search'), const Size(20, 20));
      expect(_iconSize(tester, 'home'), const Size(20, 20));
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
    // Sample points inside each icon's filled core, relative to the
    // icon box centre (24-unit viewBox scaled to the display size):
    // home wall left of the door cutout, lens centre, bubble corner
    // clear of the cut lines, left eye pill, middle menu capsule.
    const coreOffsets = <String, Offset>{
      'home': Offset(-6, 3),
      'search': Offset(-1.7, -1.7),
      'chat': Offset(-7, -6),
      'face': Offset(-3.0, -6.9),
      'menu': Offset(0, 0),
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
            final centre = _iconCenter(tester, entry.key);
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
            final floor = entry.key == 'home' ? 4.5 : 3.0;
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

    testWidgets('bar is rgba(0,0,0,0.90): luminance and transmission '
        'pinned over white and black', (tester) async {
      // Fix list point 8 with the round-2 deepening: black at 0.90
      // over white composites to RGB(26,26,26) (luminance 0.010,
      // the reference bar's measured median 23); over black it
      // stays 0. The pixel measurements pin both the luminance and
      // the 10% backdrop transmission the blur ghosts through.
      setGoldenViewport(tester);
      Future<Color> barOver(Color background) async {
        await tester.pumpWidget(
          _barApp(
            locale: const Locale('en'),
            brightness: Brightness.light,
            background: background,
          ),
        );
        await tester.pump();
        final pixelAt = await _pixels(tester);
        final home = tester.getCenter(
          find.byKey(const ValueKey('founder-nav-home')),
        );
        final search = tester.getCenter(
          find.byKey(const ValueKey('founder-nav-search')),
        );
        return pixelAt(((home.dx + search.dx) / 2).round(), home.dy.round());
      }

      final overWhite = await barOver(Colors.white);
      final overBlack = await barOver(Colors.black);
      expect(
        overWhite.r * 255,
        closeTo(26, 5),
        reason: 'bar over white is $overWhite (0.90 black => 26)',
      );
      expect(
        _luminance(overWhite),
        closeTo(0.010, 0.005),
        reason:
            'bar over white luminance '
            '${_luminance(overWhite).toStringAsFixed(4)}',
      );
      expect(
        overBlack.r * 255,
        lessThanOrEqualTo(3),
        reason: 'bar over black is $overBlack',
      );
      expect(
        overWhite.r,
        greaterThan(overBlack.r + 0.06),
        reason:
            'bar must transmit 10% of the backdrop: over white '
            '$overWhite, over black $overBlack',
      );
      // ignore: avoid_print
      print(
        'FOUNDER_NAV_BAR overWhite=$overWhite '
        'luminance=${_luminance(overWhite).toStringAsFixed(4)} '
        'overBlack=$overBlack',
      );
    });

    testWidgets('chat lines and the home door are real cutouts, and the '
        'dot paints #F04468 only in the alert state', (tester) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(
          locale: const Locale('en'),
          brightness: Brightness.light,
          background: Colors.white,
          unread: 2,
        ),
      );
      await tester.pump();
      final pixelAt = await _pixels(tester);

      Color at(Offset centre, double dx, double dy) =>
          pixelAt((centre.dx + dx).round(), (centre.dy + dy).round());

      // Chat: bubble core bright, first cut line dark (bar shows
      // through the difference cutout, no dark ink painted).
      final chat = _iconCenter(tester, 'chat');
      expect(_luminance(at(chat, -7, -6)), greaterThan(0.4));
      expect(
        _luminance(at(chat, 1, -4)),
        lessThan(0.06),
        reason: 'chat line cutout must show the bar, got ${at(chat, 1, -4)}',
      );
      // Home: wall bright, door arch dark.
      final home = _iconCenter(tester, 'home');
      expect(_luminance(at(home, -6, 3)), greaterThan(0.4));
      expect(
        _luminance(at(home, 0, 6)),
        lessThan(0.06),
        reason: 'home door cutout must show the bar, got ${at(home, 0, 6)}',
      );
      // Face: tilted eye pill and spiral mouth bottom are painted.
      final face = _iconCenter(tester, 'face');
      expect(_luminance(at(face, -3.0, -6.9)), greaterThan(0.4));
      expect(_luminance(at(face, 0, 9)), greaterThan(0.4));

      // Alert dot: centre pixel is #F04468 (240,68,104).
      final dot = tester.getCenter(
        find.byKey(const ValueKey('founder-nav-home-dot')),
      );
      final dotPixel = pixelAt(dot.dx.round(), dot.dy.round());
      expect(dotPixel.r * 255, closeTo(240, 4), reason: 'dot $dotPixel');
      expect(dotPixel.g * 255, closeTo(68, 4), reason: 'dot $dotPixel');
      expect(dotPixel.b * 255, closeTo(104, 4), reason: 'dot $dotPixel');

      // No-alert state: the same corner pixel is bar, not red.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _barApp(
          locale: const Locale('en'),
          brightness: Brightness.light,
          background: Colors.white,
          unread: 0,
        ),
      );
      await tester.pump();
      final pixelAt2 = await _pixels(tester);
      final corner = tester.getTopLeft(
        find.byKey(const ValueKey('founder-nav-icon-home')),
      );
      final cornerPixel = pixelAt2(corner.dx.round(), corner.dy.round());
      expect(
        cornerPixel.r * 255,
        lessThan(90),
        reason: 'no dot without unread, got $cornerPixel',
      );
    });

    testWidgets('no top hairline; scroll glow shows only as icon halos', (
      tester,
    ) async {
      // Fix list point 10: the top divider line is gone for good; the
      // scroll glow may only brighten faint halos around the icons.
      setGoldenViewport(tester);
      Future<({double topRow, double halo})> sample(double glow) async {
        await tester.pumpWidget(
          _barApp(
            locale: const Locale('en'),
            brightness: Brightness.light,
            glow: glow,
          ),
        );
        await tester.pump();
        final pixelAt = await _pixels(tester);
        final barTop = tester.getTopLeft(find.byType(FounderBottomNav)).dy;
        final home = _iconCenter(tester, 'home');
        // Brightest pixel on the bar's first two rows (a hairline
        // would light the whole row).
        var topRow = 0.0;
        for (var x = 20; x < 390; x += 10) {
          for (var dy = 0; dy <= 1; dy++) {
            topRow = math.max(
              topRow,
              _luminance(pixelAt(x, barTop.round() + dy)),
            );
          }
        }
        // Halo zone: between the home roof apex (centre-9.7) and
        // the halo's scaled apex (centre-11.8) -- halo paint only,
        // no icon paint.
        final halo = _luminance(
          pixelAt(home.dx.round(), (home.dy - 11).round()),
        );
        return (topRow: topRow, halo: halo);
      }

      final rest = await sample(0);
      final glowing = await sample(1);
      expect(
        rest.topRow,
        lessThan(0.06),
        reason: 'top rows must stay bar-dark at rest, got ${rest.topRow}',
      );
      expect(
        glowing.topRow,
        lessThan(0.06),
        reason: 'top rows must stay bar-dark under glow, got ${glowing.topRow}',
      );
      expect(
        glowing.halo,
        greaterThan(rest.halo + 0.015),
        reason:
            'glow must brighten the icon halo: rest ${rest.halo}, '
            'glowing ${glowing.halo}',
      );
    });

    testWidgets('backdrop blur diffuses busy content behind the bar '
        '(hard-edge count inside the bar stays near zero)', (tester) async {
      // Fix point 9 regression guard. A saveLayer around the
      // BackdropFilter (e.g. a ColorFiltered wrapper) starves it of
      // the page behind the bar: the blur never samples the
      // backdrop, so busy content shows through the 0.90 tint sharp
      // at full 10% transmission. Uniform-background pixel tests
      // cannot see that loss -- blur of a uniform field is the same
      // field -- which is how the wrapped structure shipped green.
      // A 6px checkerboard can: blurred at sigma 22 (8 in light
      // mode) it diffuses to a uniform wash with no hard edges,
      // while sharp transmission keeps a hard edge at every cell
      // border. The strip sampled is the bar's bottom strip, below
      // every icon (icons end 41dp from the bar's top), so only
      // backdrop paint is measured. The same count above the bar is
      // the positive control: it must register thousands of edges,
      // proving the scene is busy and the metric is live.
      setGoldenViewport(tester);

      Future<({int inside, double insideMax, int above, double mean})> measure(
        bool lightMode,
      ) async {
        await tester.pumpWidget(
          _barApp(
            locale: const Locale('en'),
            brightness: Brightness.light,
            lightMode: lightMode,
            checkerboardBackground: true,
          ),
        );
        await tester.pump();
        final pixelAt = await _pixels(tester);
        final barTop = tester
            .getTopLeft(find.byType(FounderBottomNav))
            .dy
            .round();

        ({int edges, double maxJump}) stats(int y0, int y1) {
          var edges = 0;
          var maxJump = 0.0;
          for (var y = y0; y <= y1; y++) {
            for (var x = 4; x < 385; x++) {
              final jump =
                  (_luminance(pixelAt(x + 1, y)) - _luminance(pixelAt(x, y)))
                      .abs();
              if (jump > 0.008) edges++;
              maxJump = math.max(maxJump, jump);
            }
          }
          for (var y = y0; y < y1; y++) {
            for (var x = 4; x <= 385; x++) {
              final jump =
                  (_luminance(pixelAt(x, y + 1)) - _luminance(pixelAt(x, y)))
                      .abs();
              if (jump > 0.008) edges++;
              maxJump = math.max(maxJump, jump);
            }
          }
          return (edges: edges, maxJump: maxJump);
        }

        final inside = stats(barTop + 54, barTop + 67);
        final above = stats(barTop - 40, barTop - 10);
        var sum = 0.0;
        var n = 0;
        for (var y = barTop + 54; y <= barTop + 67; y++) {
          for (var x = 4; x <= 385; x++) {
            sum += _luminance(pixelAt(x, y));
            n++;
          }
        }
        return (
          inside: inside.edges,
          insideMax: inside.maxJump,
          above: above.edges,
          mean: sum / n,
        );
      }

      for (final lightMode in [false, true]) {
        final m = await measure(lightMode);
        expect(
          m.above,
          greaterThan(500),
          reason:
              'positive control: the checkerboard above the bar must '
              'register hard edges, got ${m.above}',
        );
        expect(
          m.inside,
          lessThanOrEqualTo(4),
          reason:
              'blurred checkerboard inside the bar must keep ~no hard '
              'edges (lightMode=$lightMode), got ${m.inside} -- sharp '
              'transmission means the backdrop blur is not sampling '
              'the page behind the bar',
        );
        expect(
          m.insideMax,
          lessThan(0.008),
          reason:
              'worst adjacent luminance jump inside the bar '
              '(lightMode=$lightMode) is ${m.insideMax}',
        );
        expect(
          m.mean,
          greaterThan(0.002),
          reason:
              'the bar strip must still transmit the diffused '
              'backdrop wash (not opaque; 10% of the checkerboard '
              'wash is ~0.004), mean luminance ${m.mean}',
        );
        // ignore: avoid_print
        print(
          'FOUNDER_NAV_BLUR lightMode=$lightMode insideEdges=${m.inside} '
          'insideMax=${m.insideMax.toStringAsFixed(4)} '
          'aboveEdges=${m.above} mean=${m.mean.toStringAsFixed(4)}',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('round 2: bar luminance tracks the content behind it '
        'and deepens to the reference median', (tester) async {
      // ChatGPT round 2, background point. The reference bar
      // (572958_1_jive.jpg) measures median luminance 23 with real
      // spread (p25 0, p75 56): a deep transparent black over live
      // blurred content, not a flat charcoal slab. The 0.82 tint
      // composited to a uniform 46 over light content -- the
      // rejected charcoal. At 0.90 the bar over uniform white must
      // sit at ~25 (<= 30), and with rich content behind it the
      // bar's own luminance must vary with that content: two rich
      // backdrops of different mean brightness give measurably
      // different bar means, each with real internal spread, while
      // a uniform backdrop stays flat (the control proving the
      // spread comes from the content, not the bar). The strip
      // sampled is below every icon, so only backdrop paint is
      // measured; the same strip above the bar is the positive
      // control that each rich scene is really rich.
      setGoldenViewport(tester);

      const darkRich = [
        Color(0xFF12121C),
        Color(0xFF5E548E),
        Color(0xFF1F2A2A),
        Color(0xFF7A6A2F),
        Color(0xFF2C2C3A),
        Color(0xFF4A2C3D),
      ];
      const lightRich = [
        Color(0xFFFFFFFF),
        Color(0xFFA8C6FA),
        Color(0xFFFFE9A8),
        Color(0xFF9AD1A5),
        Color(0xFFFFF6F0),
        Color(0xFFC9B8F5),
      ];

      Future<({double mean, double std, double aboveStd})> measure({
        Color background = Colors.white,
        List<Color>? palette,
      }) async {
        await tester.pumpWidget(
          _barApp(
            locale: const Locale('en'),
            brightness: Brightness.light,
            background: background,
            richPalette: palette,
          ),
        );
        await tester.pump();
        final pixelAt = await _pixels(tester);
        final barTop = tester
            .getTopLeft(find.byType(FounderBottomNav))
            .dy
            .round();

        ({double mean, double std}) stats(int y0, int y1) {
          var sum = 0.0;
          var sumSq = 0.0;
          var n = 0;
          for (var y = y0; y <= y1; y++) {
            for (var x = 4; x <= 385; x++) {
              final c = pixelAt(x, y);
              final gray = (c.r + c.g + c.b) / 3 * 255;
              sum += gray;
              sumSq += gray * gray;
              n++;
            }
          }
          final mean = sum / n;
          return (
            mean: mean,
            std: math.sqrt(math.max(0.0, sumSq / n - mean * mean)),
          );
        }

        final inside = stats(barTop + 54, barTop + 67);
        final above = stats(barTop - 40, barTop - 10);
        await tester.pumpWidget(const SizedBox.shrink());
        return (mean: inside.mean, std: inside.std, aboveStd: above.std);
      }

      final uniform = await measure();
      final dark = await measure(palette: darkRich);
      final light = await measure(palette: lightRich);

      expect(
        uniform.mean,
        lessThanOrEqualTo(30),
        reason:
            'bar over uniform light content must deepen to the '
            'reference median (~23-25 at 0.90), got ${uniform.mean} '
            '-- 46 is the rejected 0.82 charcoal',
      );
      expect(
        uniform.std,
        lessThanOrEqualTo(1.0),
        reason:
            'control: a uniform backdrop must leave the bar flat, '
            'std ${uniform.std}',
      );
      for (final (name, m) in [('dark', dark), ('light', light)]) {
        expect(
          m.aboveStd,
          greaterThan(15),
          reason:
              'positive control: the $name rich scene above the bar '
              'must really vary, std ${m.aboveStd}',
        );
        expect(
          m.std,
          greaterThanOrEqualTo(1.6),
          reason:
              'bar over $name rich content must carry the blurred '
              'content variance, std ${m.std}',
        );
      }
      expect(
        dark.mean,
        lessThanOrEqualTo(30),
        reason:
            'bar over dark rich content must stay near the '
            'reference median, got ${dark.mean}',
      );
      expect(
        (light.mean - dark.mean).abs(),
        greaterThanOrEqualTo(6),
        reason:
            'bar mean must track the backdrop: dark ${dark.mean}, '
            'light ${light.mean}',
      );
      // ignore: avoid_print
      print(
        'FOUNDER_NAV_ROUND2 uniform mean=${uniform.mean.toStringAsFixed(1)} '
        'std=${uniform.std.toStringAsFixed(2)} '
        'dark mean=${dark.mean.toStringAsFixed(1)} '
        'std=${dark.std.toStringAsFixed(2)} '
        'light mean=${light.mean.toStringAsFixed(1)} '
        'std=${light.std.toStringAsFixed(2)}',
      );
    });

    testWidgets('round 3: rich neutral text reads through the bar '
        '(percentiles, transmission, tint neutrality)', (tester) async {
      // ChatGPT round 3, background point. The reference bar
      // (572958_1_jive.jpg, coordinator measurements 2026-12-17)
      // is a near-black base (median 2) carrying readable blurred
      // text: p90 62, p95 82, 21.2% of pixels above 40, channel
      // spread 0.08. The 0.90 bar on master 97f47b36 measured
      // p95 25.07, 0.000 above 40 and spread 5.80 on the coloured
      // scroll scene -- flat and cast. Targets on this rich
      // neutral text fixture (icon cells excluded, lum on the
      // 0-255 scale): p90 >= 45, frac>40 >= 0.12, mean 12-35,
      // mean channel spread <= 2. The p95 target is 50, not the
      // reference's 82: at tint 0.78 pure white transmits
      // 255*0.22 = 56.1, so 56 is the physical cap of any backdrop
      // pixel and a >= 60 assertion could never pass; 50 keeps the
      // red proof (master measures 25.07, and the 0.90 cap is 26)
      // while sitting under the cap with margin. Red proof: on
      // the 0.90 code this test fails p90/p95/frac>40 outright
      // (cap 26); the spread assertion guards tint neutrality
      // going forward (a coloured tint would raise it; master's
      // coloured-scene spread was 5.80).
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(
          locale: const Locale('ar'),
          brightness: Brightness.light,
          richTextBackground: true,
        ),
      );
      await tester.pump();
      final pixelAt = await _pixels(tester);
      final barTop = tester.getTopLeft(find.byType(FounderBottomNav)).dy;
      final centres = [
        for (final name in ['home', 'search', 'chat', 'face', 'menu'])
          _iconCenter(tester, name),
      ];
      bool inIconCell(int x, int y) {
        for (final c in centres) {
          if ((x - c.dx).abs() <= 16 && (y - c.dy).abs() <= 17) return true;
        }
        return false;
      }

      final lums = <double>[];
      var spreadSum = 0.0;
      var maxSpread = 0.0;
      var maxSpreadAt = '';
      for (var y = (barTop + 2).round(); y <= (barTop + 63).round(); y++) {
        for (var x = 4; x <= 385; x++) {
          if (inIconCell(x, y)) continue;
          final c = pixelAt(x, y);
          final r = c.r * 255, g = c.g * 255, b = c.b * 255;
          lums.add((r + g + b) / 3);
          final sp =
              math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
          spreadSum += sp;
          if (sp > maxSpread) {
            maxSpread = sp;
            maxSpreadAt = '$x,$y rgb=${r.round()},${g.round()},${b.round()}';
          }
        }
      }
      lums.sort();
      double pct(double p) => lums[(p * (lums.length - 1)).round()];
      final mean = lums.reduce((a, b) => a + b) / lums.length;
      final frac40 = lums.where((v) => v > 40).length / lums.length;
      final spread = spreadSum / lums.length;
      // ignore: avoid_print
      print(
        'FOUNDER_NAV_RICHTEXT p90=${pct(0.90).toStringAsFixed(1)} '
        'p95=${pct(0.95).toStringAsFixed(1)} '
        'frac40=${frac40.toStringAsFixed(3)} '
        'mean=${mean.toStringAsFixed(1)} '
        'spread=${spread.toStringAsFixed(2)} n=${lums.length} '
        'maxSpread=${maxSpread.toStringAsFixed(1)}@$maxSpreadAt',
      );
      expect(
        pct(0.90),
        greaterThanOrEqualTo(45),
        reason: 'rich text must read through the bar: p90 ${pct(0.90)}',
      );
      expect(
        pct(0.95),
        greaterThanOrEqualTo(50),
        reason:
            'p95 ${pct(0.95)} (cap 56 at tint 0.78; master 97f47b36 '
            'measured 25.07)',
      );
      expect(
        frac40,
        greaterThanOrEqualTo(0.12),
        reason: 'frac lum>40 is $frac40 (master measured 0.000)',
      );
      expect(
        mean,
        inInclusiveRange(12, 35),
        reason: 'strip mean $mean must stay in the reference band',
      );
      expect(
        spread,
        lessThanOrEqualTo(2),
        reason:
            'tint must stay neutral: mean channel spread $spread '
            '(reference 0.08; master coloured scene 5.80)',
      );
    });

    testWidgets('round 3: rest has no halo band, scroll glow raises it', (
      tester,
    ) async {
      // Founder order: the icons glow with scroll movement; at
      // rest they stay sharp with no halo (round-3 measurements:
      // rest halo/core ratios 0.11-0.52 are antialias greys only).
      // Band = ring around each icon box (expanded 17/18, minus
      // expanded 12/13); baseline = the bar strip below the icons
      // in the same render. At glow 0 the band mean must sit at
      // the baseline (no halo paint exists); at glow 1 it must
      // rise clearly above the rest band.
      setGoldenViewport(tester);
      Future<({double band, double strip})> measure(double glow) async {
        await tester.pumpWidget(
          _barApp(
            locale: const Locale('en'),
            brightness: Brightness.light,
            glow: glow,
          ),
        );
        await tester.pump();
        final pixelAt = await _pixels(tester);
        final barTop = tester.getTopLeft(find.byType(FounderBottomNav)).dy;
        double lum255(int x, int y) {
          final c = pixelAt(x, y);
          return (c.r + c.g + c.b) / 3 * 255;
        }

        var bandSum = 0.0;
        var bandN = 0;
        for (final name in ['home', 'search', 'chat', 'face', 'menu']) {
          final c = _iconCenter(tester, name);
          for (var y = (c.dy - 18).round(); y <= (c.dy + 18).round(); y++) {
            for (var x = (c.dx - 17).round(); x <= (c.dx + 17).round(); x++) {
              if ((x - c.dx).abs() <= 12 && (y - c.dy).abs() <= 13) continue;
              bandSum += lum255(x, y);
              bandN++;
            }
          }
        }
        var stripSum = 0.0;
        var stripN = 0;
        for (var y = (barTop + 54).round(); y <= (barTop + 67).round(); y++) {
          for (var x = 4; x <= 385; x++) {
            stripSum += lum255(x, y);
            stripN++;
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        return (band: bandSum / bandN, strip: stripSum / stripN);
      }

      final rest = await measure(0);
      final scroll = await measure(1);
      // ignore: avoid_print
      print(
        'FOUNDER_NAV_HALO restBand=${rest.band.toStringAsFixed(1)} '
        'restStrip=${rest.strip.toStringAsFixed(1)} '
        'scrollBand=${scroll.band.toStringAsFixed(1)} '
        'scrollStrip=${scroll.strip.toStringAsFixed(1)}',
      );
      expect(
        rest.band,
        lessThanOrEqualTo(rest.strip + 3),
        reason:
            'at rest the halo band must equal the bar baseline: '
            'band ${rest.band}, baseline ${rest.strip}',
      );
      expect(
        scroll.band,
        greaterThan(rest.band + 4),
        reason:
            'scroll glow must raise the halo band: rest ${rest.band}, '
            'scroll ${scroll.band}',
      );
    });
  });

  group('goldens', () {
    setUpAll(() async {
      await loadGoldenFonts(cairoWeights: const [400, 700]);
    });

    // Alert state (unread dot visible) in all four variants, plus the
    // no-alert state: fix list point 15 verifies both.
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

    testWidgets('founder bottom nav golden ar_light_noalert', (tester) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(
          locale: const Locale('ar'),
          brightness: Brightness.light,
          background: Colors.white,
          unread: 0,
          busyBackground: true,
        ),
      );
      await tester.pump();
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/founder_bottom_nav_ar_light_noalert.png'),
      );
      await drainSystemFontsChange(tester);
    });

    // Round-2 scroll state: rich card content scrolled behind the
    // bar, showing through the deep tint blurred (never a flat
    // slab), with the scroll glow up.
    testWidgets('founder bottom nav golden ar_light_scroll', (tester) async {
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _barApp(
          locale: const Locale('ar'),
          brightness: Brightness.light,
          background: Colors.white,
          unread: 2,
          glow: 0.6,
          richCards: true,
        ),
      );
      await tester.pump();
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/founder_bottom_nav_ar_light_scroll.png'),
      );
      await drainSystemFontsChange(tester);
    });
  });
}
