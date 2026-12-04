// =============================================================================
// DelWaQty intro: "Magical Summoning".
//
// The genie is summoned out of gold-violet lamp smoke over one of the dark
// auth scenes (random per launch, same pick as the login screen).
//
// Timeline (seconds, one AnimationController of 5.6s):
//   0.0-0.6  background fade-in, violet overlay, fine gold particles
//   0.6-1.8  smoke thread spirals up, genie materializes bottom-up (0.72->1.04)
//   1.8-3.2  soft energy wave behind him, aura appears, light sweep on turban
//   3.2-4.1  "DelwaQty", then gold "دلوقتي", then the two taglines
//   4.1-5.0  settle: breathing glow, 2-3 particles move, genie floats 2-3 px
//   5.0-5.6  aura dims, content lifts and fades, then route to /login
//
// Performance: a single controller, layers split by RepaintBoundary, about 30
// particles, precomputed smoke paths, no per-frame full-screen blur. With the
// system "remove animations" setting the final frame simply fades in.
// =============================================================================
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'auth/auth_kit.dart';

class IntroAssets {
  IntroAssets._();

  static const String logo = 'assets/egypt/delwaqty_logo_mark.webp';
}

/// Intro timeline constants, exposed for tests.
class IntroTimeline {
  IntroTimeline._();

  static const double total = 5.6;
  static const int particleCount = 30;
  static const Duration duration = Duration(milliseconds: 5600);
  static const Duration reducedHold = Duration(milliseconds: 1800);
}

class DelwaIntroScene extends StatefulWidget {
  const DelwaIntroScene({super.key, this.onFinished});

  /// Called once when the intro animation finishes, instead of the
  /// historical hard `go('/login')`: the splash page owns the next route
  /// and only moves once the auth restore has settled (T3/T4). When null,
  /// the old behaviour is kept so any other caller is unaffected.
  final VoidCallback? onFinished;

  @override
  State<DelwaIntroScene> createState() => _DelwaIntroSceneState();
}

class _DelwaIntroSceneState extends State<DelwaIntroScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Timer? _navTimer;
  bool _navigated = false;
  bool _reduced = false;

  static const _gold = Color(0xFFF5C76B);
  static const _textNearWhite = Color(0xFFF7F7FA);
  static const _gradientPurple = Color(0xFF6C3CEB);
  static const _gradientBlue = Color(0xFF4057D8);
  static const _gradientCyan = Color(0xFF19C8C8);

  static const _wordmarkStyle = TextStyle(
    fontFamily: 'Cairo',
    fontSize: 34,
    fontWeight: FontWeight.w700,
    color: Colors.white,
    letterSpacing: 1.2,
  );
  double _gradWhiteEnd = 0.5;
  late double _gradBlueStop = _gradWhiteEnd + (1 - _gradWhiteEnd) * 0.5111;

  late final List<IntroParticle> _particles = IntroParticle.generate(
    IntroTimeline.particleCount,
  );
  Size? _smokeBox;
  List<Path> _smokePaths = const [];

  void _measureWordmark(TextScaler textScaler) {
    final tp = TextPainter(
      text: const TextSpan(text: 'DelwaQty', style: _wordmarkStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    double aEnd = tp.width * 0.625;
    if (tp.width > 0) {
      final box = tp.getBoxesForSelection(
        const TextSelection(baseOffset: 4, extentOffset: 5),
      );
      if (box.isNotEmpty) aEnd = box.first.right;
    }
    _gradWhiteEnd = tp.width > 0 ? aEnd / tp.width : 0.5;
    _gradBlueStop = _gradWhiteEnd + (1 - _gradWhiteEnd) * 0.5111;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measureWordmark(MediaQuery.textScalerOf(context));
  }

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: IntroTimeline.duration);
    _reduced = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    if (_reduced) {
      _navTimer = Timer(IntroTimeline.reducedHold, _go);
    } else {
      _ctrl.forward();
      _navTimer = Timer(IntroTimeline.duration, _go);
    }
  }

  void _go() {
    if (!mounted || _navigated) return;
    _navigated = true;
    if (widget.onFinished != null) {
      widget.onFinished!();
      return;
    }
    context.go('/login');
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  static double _ph(double s, double a, double b) =>
      ((s - a) / (b - a)).clamp(0.0, 1.0);

  /// Current time in seconds; frozen on the settled frame when reduced.
  double get _s => _reduced ? 4.6 : _ctrl.value * IntroTimeline.total;

  void _ensureSmoke(Size box) {
    if (_smokeBox == box) return;
    _smokeBox = box;
    _smokePaths = buildIntroSmokePaths(box);
  }

  Widget _layer(Widget Function(double s) build, {Widget? child}) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: child,
        builder: (_, c) => build(_s),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = mq.size.width;
    final h = mq.size.height;
    final compact = h < 560;
    final logoSize = math.min(w * 0.52, h * 0.30).clamp(110.0, 250.0);
    final logoCenterY = h * (compact ? 0.31 : 0.35);
    final boxW = logoSize * 1.55;
    final boxH = logoSize * 1.35;
    _ensureSmoke(Size(boxW, boxH));
    final scene = AuthKit.sceneFor(Brightness.dark);
    final dpr = mq.devicePixelRatio;

    final stack = Stack(
      fit: StackFit.expand,
      children: [
        // 1) Background + violet overlay (static after the first 0.6 s).
        _layer((s) {
          final fade = Curves.easeIn.transform(_ph(s, 0, 0.6));
          return Opacity(
            opacity: fade,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  scene,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  cacheWidth: (w * dpr).round().clamp(480, 900),
                  gaplessPlayback: true,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x8C12062E),
                        Color(0x6612062E),
                        Color(0x9912062E),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
        // 2) Aura: inner shadow, glow, energy wave, smoke, particles.
        Positioned(
          left: (w - boxW) / 2,
          top: logoCenterY - boxH / 2,
          width: boxW,
          height: boxH,
          child: _layer(
            (s) => Transform.translate(
              offset: Offset(
                0,
                -30 * Curves.easeIn.transform(_ph(s, 5.0, 5.6)),
              ),
              child: CustomPaint(
                painter: IntroAuraPainter(
                  s: s,
                  smokePaths: _smokePaths,
                  particles: _particles,
                  reducedMotion: _reduced,
                ),
                size: Size(boxW, boxH),
              ),
            ),
          ),
        ),
        // 3) Genie.
        Positioned(
          left: 0,
          right: 0,
          top: logoCenterY - logoSize / 2,
          child: _layer((s) {
            final r = Curves.easeOutCubic.transform(_ph(s, 0.6, 1.8));
            final scale = s < 1.8
                ? 0.72 + 0.32 * r
                : 1.04 - 0.04 * Curves.easeOut.transform(_ph(s, 1.8, 2.4));
            final opacity =
                Curves.easeOut.transform(_ph(s, 0.6, 1.2)) *
                (1 - Curves.easeIn.transform(_ph(s, 5.0, 5.6)));
            final float = _reduced
                ? 0.0
                : 2.5 * math.sin(math.max(0, s - 4.1) * math.pi);
            final lift = -30 * Curves.easeIn.transform(_ph(s, 5.0, 5.6));
            Widget genie = Image.asset(
              IntroAssets.logo,
              width: logoSize,
              height: logoSize,
              cacheWidth: (logoSize * dpr).round(),
              cacheHeight: (logoSize * dpr).round(),
              fit: BoxFit.contain,
              gaplessPlayback: true,
            );
            if (r < 1) {
              final edge = r * 1.3;
              genie = ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (b) => LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: const [Colors.white, Colors.white, Color(0x00FFFFFF)],
                  stops: [
                    0.0,
                    (edge - 0.3).clamp(0.0, 1.0),
                    edge.clamp(0.0, 1.0),
                  ],
                ).createShader(b),
                child: genie,
              );
            }
            // Light sweep across the turban (2.0-3.2 s).
            final u = _ph(s, 2.0, 3.2);
            if (u > 0 && u < 1) {
              final c = -0.2 + 1.4 * Curves.easeInOut.transform(u);
              genie = ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (b) => LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: const [
                    Color(0x00FFE7AD),
                    Color(0x66FFE7AD),
                    Color(0x00FFE7AD),
                  ],
                  stops: [
                    (c - 0.12).clamp(0.0, 1.0),
                    c.clamp(0.0, 1.0),
                    (c + 0.12).clamp(0.0, 1.0),
                  ],
                ).createShader(Rect.fromLTWH(0, 0, b.width, b.height * 0.55)),
                child: genie,
              );
            }
            return Center(
              child: Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, float + lift),
                  child: Transform.scale(scale: scale, child: genie),
                ),
              ),
            );
          }),
        ),
        // 4) Typography.
        Positioned(
          left: 16,
          right: 16,
          top: logoCenterY + logoSize / 2 + (compact ? 4 : 10),
          child: _layer((s) {
            final fade =
                Curves.easeOutCubic.transform(_ph(s, 3.2, 3.7)) *
                (1 - Curves.easeIn.transform(_ph(s, 5.0, 5.6)));
            final slide =
                18 * (1 - Curves.easeOutCubic.transform(_ph(s, 3.2, 3.8)));
            return Opacity(
              opacity: fade,
              child: Transform.translate(
                offset: Offset(0, slide),
                child: _typography(s, compact),
              ),
            );
          }),
        ),
        // 5) Egypt card (top) and footer.
        _layer((s) {
          final f =
              Curves.easeOutCubic.transform(_ph(s, 0.3, 0.9)) *
              (1 - Curves.easeIn.transform(_ph(s, 5.2, 5.6)));
          return Opacity(opacity: f, child: _egyptCard());
        }),
        _layer((s) {
          final f =
              Curves.easeOutCubic.transform(_ph(s, 0.5, 1.1)) *
              (1 - Curves.easeIn.transform(_ph(s, 5.2, 5.6)));
          return Opacity(opacity: f, child: _footer());
        }),
      ],
    );

    return Scaffold(
      backgroundColor: const Color(0xFF12062E),
      body: _reduced
          ? TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 400),
              builder: (_, v, c) => Opacity(opacity: v, child: c),
              child: stack,
            )
          : stack,
    );
  }

  Widget _typography(double s, bool compact) {
    final dal = Curves.easeOutCubic.transform(_ph(s, 3.5, 4.0));
    final tag1 = Curves.easeOutCubic.transform(_ph(s, 3.8, 4.2));
    final tag2 = Curves.easeOutCubic.transform(_ph(s, 3.9, 4.3));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Directionality(
          textDirection: TextDirection.ltr,
          child: ShaderMask(
            shaderCallback: (Rect bounds) => LinearGradient(
              colors: const [
                Color(0xFFFFFFFF),
                Color(0xFFF7F7FA),
                _gradientPurple,
                _gradientBlue,
                _gradientCyan,
              ],
              stops: [0.0, _gradWhiteEnd, _gradWhiteEnd, _gradBlueStop, 1.0],
            ).createShader(bounds),
            child: const Text('DelwaQty', style: _wordmarkStyle),
          ),
        ),
        SizedBox(height: compact ? 4 : 6),
        Opacity(
          opacity: dal,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: ShaderMask(
              shaderCallback: (Rect bounds) => const LinearGradient(
                colors: [
                  Color(0xFFFFF3C4),
                  Color(0xFFF4C96B),
                  Color(0xFFFFF6D6),
                ],
              ).createShader(bounds),
              child: Text(
                'دلوقتي',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 27,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 0.6,
                  shadows: [
                    Shadow(
                      color: _gold.withValues(alpha: 0.55 * dal),
                      blurRadius: 14,
                    ),
                    const Shadow(
                      color: Color(0x66000000),
                      blurRadius: 12,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: compact ? 6 : 10),
        Opacity(
          opacity: tag1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF140B30).withValues(alpha: 0.44),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _gold.withValues(alpha: 0.34)),
            ),
            child: const Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                'كل احتياجاتك... في تطبيق واحد',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFFFDF7),
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: compact ? 3 : 6),
        Opacity(
          opacity: tag2,
          child: Text(
            'Every need. One app.',
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFFF6E3B4).withValues(alpha: 0.86),
              letterSpacing: 1.1,
            ),
          ),
        ),
      ],
    );
  }

  Widget _egyptCard() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(top: 10, end: 14, start: 44),
        child: Align(
          alignment: AlignmentDirectional.topEnd,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF0E0826).withValues(alpha: 0.38),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _gold.withValues(alpha: 0.34)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    'مصر',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFF7D47B),
                      letterSpacing: 0.5,
                      shadows: [
                        Shadow(
                          color: Color(0x66000000),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                const Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    'دائمًا بتقدم للعالم',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFFFF9EC),
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    'Egypt',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFF5D076).withValues(alpha: 0.9),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    'Always moving the world forward',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: _textNearWhite.withValues(alpha: 0.78),
                      letterSpacing: 0.3,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer() {
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF0E0826).withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _gold.withValues(alpha: 0.28)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    'صنع في مصر 🇪🇬',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFF6D788),
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    'Made in Egypt 🇪🇬',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: _textNearWhite.withValues(alpha: 0.85),
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Two incomplete smoke paths (left and right of the genie), built once per
/// box size in the unit of the box.
List<Path> buildIntroSmokePaths(Size b) {
  final w = b.width;
  final h = b.height;
  // Left thread: from the lamp point (bottom centre) spiralling up and left.
  final left = Path()
    ..moveTo(w * 0.44, h * 0.98)
    ..cubicTo(w * 0.10, h * 0.90, w * 0.02, h * 0.62, w * 0.20, h * 0.50)
    ..cubicTo(w * 0.36, h * 0.40, w * 0.12, h * 0.26, w * 0.10, h * 0.16);
  // Right thread: mirrored but not symmetrical.
  final right = Path()
    ..moveTo(w * 0.56, h * 0.98)
    ..cubicTo(w * 0.86, h * 0.92, w * 1.0, h * 0.66, w * 0.82, h * 0.54)
    ..cubicTo(w * 0.66, h * 0.44, w * 0.90, h * 0.30, w * 0.92, h * 0.22);
  return [left, right];
}

class IntroParticle {
  const IntroParticle(
    this.x,
    this.y,
    this.speed,
    this.phase,
    this.size,
    this.gold,
  );

  final double x; // 0..1 in the aura box
  final double y;
  final double speed;
  final double phase;
  final double size;
  final bool gold;

  static List<IntroParticle> generate(int n) {
    final r = math.Random(7);
    return List.generate(
      n,
      (i) => IntroParticle(
        0.12 + r.nextDouble() * 0.76,
        0.15 + r.nextDouble() * 0.8,
        0.025 + r.nextDouble() * 0.06,
        r.nextDouble() * math.pi * 2,
        0.9 + r.nextDouble() * 1.8,
        r.nextDouble() > 0.2,
      ),
    );
  }
}

/// Aura layer painter, public so tests can time it.
class IntroAuraPainter extends CustomPainter {
  IntroAuraPainter({
    required this.s,
    required this.smokePaths,
    required this.particles,
    required this.reducedMotion,
  });

  final double s;
  final List<Path> smokePaths;
  final List<IntroParticle> particles;
  final bool reducedMotion;

  static double _ph(double s, double a, double b) =>
      ((s - a) / (b - a)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final dim = 1 - 0.7 * Curves.easeIn.transform(_ph(s, 5.0, 5.6));
    final center = Offset(size.width / 2, size.height * 0.58);

    // Deep-purple inner shadow behind the genie (keeps the figure readable on
    // bright scenes).
    final shadowIn = Curves.easeOut.transform(_ph(s, 0.4, 1.4)) * dim;
    if (shadowIn > 0) {
      final rect = Rect.fromCenter(
        center: center,
        width: size.width * 1.2,
        height: size.height * 1.1,
      );
      canvas.drawOval(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            size.width * 0.62,
            [
              const Color(0xFF32105F).withValues(alpha: 0.55 * shadowIn),
              const Color(0xFF4C1D95).withValues(alpha: 0.35 * shadowIn),
              const Color(0x004C1D95),
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
    }

    // Golden-violet glow behind chest and shoulders, then slow breathing.
    final glowIn = Curves.easeOut.transform(_ph(s, 1.8, 3.2));
    if (glowIn > 0) {
      final breathe = s > 4.1
          ? 0.88 + 0.12 * math.sin((s - 4.1) * math.pi * 0.9)
          : 1.0;
      final a = glowIn * breathe * dim;
      canvas.drawCircle(
        center,
        size.width * 0.5,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            size.width * 0.5,
            [
              const Color(0xFFF5C76B).withValues(alpha: 0.48 * a),
              const Color(0xFF6D28D9).withValues(alpha: 0.40 * a),
              const Color(0x006D28D9),
            ],
            const [0.0, 0.5, 1.0],
          ),
      );
    }

    // One soft energy wave (1.8-3.2 s), wide and faint, not a neon ring.
    final wave = _ph(s, 1.8, 3.2);
    if (wave > 0 && wave < 1) {
      final radius =
          size.width * (0.28 + 0.34 * Curves.easeOutCubic.transform(wave));
      final alpha = (1 - wave) * 0.14 * dim;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.04
          ..color = const Color(0xFFF5C76B).withValues(alpha: alpha),
      );
    }

    // Smoke threads: grow 0.6-1.8 s, then stay as a faint trail.
    final grow = Curves.easeOutCubic.transform(_ph(s, 0.6, 1.8));
    if (grow > 0) {
      final trail = 1 - 0.6 * Curves.easeInOut.transform(_ph(s, 3.2, 4.4));
      final a = trail * dim;
      // Tapered threads: 10 chunks per path, thinner and fainter toward the tip.
      const chunks = 10;
      for (final path in smokePaths) {
        for (final m in path.computeMetrics()) {
          final end = m.length * grow;
          for (var k = 0; k < chunks; k++) {
            final f = k / chunks;
            final from = end * f;
            final to = end * (k + 1) / chunks;
            if (to <= from) continue;
            final seg = m.extractPath(from, to + 1);
            final taper = 1 - 0.75 * f;
            final fa = a * (1 - 0.6 * f);
            canvas.drawPath(
              seg,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeWidth = size.width * 0.07 * taper
                ..color = const Color(0xFF6D28D9).withValues(alpha: 0.12 * fa),
            );
            canvas.drawPath(
              seg,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeWidth = size.width * 0.03 * taper
                ..color = const Color(0xFFF5C76B).withValues(alpha: 0.22 * fa),
            );
            canvas.drawPath(
              seg,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeWidth = size.width * 0.008 * taper
                ..color = const Color(0xFFFFE7AD).withValues(alpha: 0.6 * fa),
            );
          }
        }
      }
    }

    // Particles: fine gold early, rising sparks, then only 3 keep moving.
    final pIn = Curves.easeOut.transform(_ph(s, 0.0, 0.8));
    if (pIn > 0) {
      final paint = Paint();
      for (var i = 0; i < particles.length; i++) {
        final p = particles[i];
        final moving = i < 3;
        final tp = (moving || reducedMotion)
            ? (reducedMotion ? 4.1 : s)
            : math.min(s, 4.1);
        // Early particles cluster near the centre, then spread.
        final spread = Curves.easeOut.transform(_ph(tp, 0.0, 2.4));
        final dx = (p.x - 0.5) * spread + 0.5;
        final base = 0.62 + (p.y - 0.62) * spread;
        final dy = base - (p.speed * tp) % 0.5;
        final tw = 0.5 + 0.5 * math.sin(tp * 3 + p.phase);
        final settle = moving ? 1.0 : 0.35 + 0.65 * (1 - _ph(s, 4.1, 4.8));
        final alpha = (0.15 + 0.7 * tw) * pIn * settle * dim;
        if (alpha <= 0.01) continue;
        paint.color =
            (p.gold ? const Color(0xFFFFE7AD) : const Color(0xFF528BFF))
                .withValues(alpha: alpha.clamp(0.0, 1.0));
        canvas.drawCircle(
          Offset(dx * size.width, dy.clamp(0.0, 1.0) * size.height),
          p.size,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(IntroAuraPainter old) => old.s != s;
}
