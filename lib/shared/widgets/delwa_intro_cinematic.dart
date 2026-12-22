import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Assets used by the fixed night launch scene.
abstract final class IntroAssets {
  static const String skyline = 'assets/branding/splash_skyline_night.webp';
  static const String lockup = 'assets/branding/logo_splash_stacked_light.webp';
}

/// Launch timing, exposed for the widget and geometry tests.
abstract final class IntroTimeline {
  static const Duration skylineIn = Duration(milliseconds: 200);
  static const Duration skylineSettled = Duration(milliseconds: 900);
  static const Duration lockupIn = Duration(milliseconds: 900);
  static const Duration lockupSettled = Duration(milliseconds: 1500);
  static const Duration taglineIn = Duration(milliseconds: 1500);
  static const Duration taglineSettled = Duration(milliseconds: 1900);
  static const Duration ruleIn = Duration(milliseconds: 1900);
  static const Duration animationSettled = Duration(milliseconds: 2100);
  static const Duration minimumLook = Duration(milliseconds: 2400);
  static const Duration firstRouteCap = Duration(milliseconds: 3000);
  static const Duration crossFade = Duration(milliseconds: 240);
  static const Duration skylineBreathDelay = Duration(seconds: 6);
  static const Duration skylineBreathHalfCycle = Duration(milliseconds: 1800);
}

/// Holds the settled intro until both the minimum look and the first routed
/// frame are ready. The cap is a checkpoint, not a timeout that hides the art.
class IntroLaunchReadiness extends ChangeNotifier {
  IntroLaunchReadiness({
    Duration minimumLook = IntroTimeline.minimumLook,
    Duration firstRouteCap = IntroTimeline.firstRouteCap,
    this.onSettled,
    this.onFirstRouteFrame,
    this.onFirstRouteCap,
  }) {
    _minimumTimer = Timer(minimumLook, _markMinimumElapsed);
    _capTimer = Timer(firstRouteCap, _markCapElapsed);
  }

  final ValueChanged<Duration>? onSettled;
  final ValueChanged<Duration>? onFirstRouteFrame;
  final VoidCallback? onFirstRouteCap;
  final Stopwatch _clock = Stopwatch()..start();
  Timer? _minimumTimer;
  Timer? _capTimer;
  bool _minimumReached = false;
  bool _firstRouteReady = false;
  bool _capReached = false;
  Duration? settledElapsed;
  Duration? firstRouteFrameElapsed;

  bool get minimumReached => _minimumReached;
  bool get firstRouteReady => _firstRouteReady;
  bool get firstRouteCapReached => _capReached;
  bool get canFade => _minimumReached && _firstRouteReady;

  void _markMinimumElapsed() {
    if (_minimumReached) return;
    _minimumReached = true;
    settledElapsed = _clock.elapsed;
    onSettled?.call(settledElapsed!);
    notifyListeners();
  }

  void _markCapElapsed() {
    if (_capReached) return;
    _capReached = true;
    if (!_firstRouteReady) onFirstRouteCap?.call();
    notifyListeners();
  }

  void reportFirstRouteFrame() {
    if (_firstRouteReady) return;
    _firstRouteReady = true;
    firstRouteFrameElapsed = _clock.elapsed;
    onFirstRouteFrame?.call(firstRouteFrameElapsed!);
    notifyListeners();
  }

  @override
  void dispose() {
    _minimumTimer?.cancel();
    _capTimer?.cancel();
    super.dispose();
  }
}

/// A null router child is not a routed frame. Keep the launch cover in place
/// until Router supplies a real child, then report its first painted frame.
class IntroFirstRouteFrameReporter extends StatefulWidget {
  const IntroFirstRouteFrameReporter({
    required this.readiness,
    required this.child,
    super.key,
  });

  final IntroLaunchReadiness readiness;
  final Widget? child;

  @override
  State<IntroFirstRouteFrameReporter> createState() =>
      _IntroFirstRouteFrameReporterState();
}

class _IntroFirstRouteFrameReporterState
    extends State<IntroFirstRouteFrameReporter> {
  bool _reported = false;
  bool _reportScheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleReport();
  }

  @override
  void didUpdateWidget(covariant IntroFirstRouteFrameReporter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.readiness != widget.readiness) _reported = false;
    if (oldWidget.child == null || oldWidget.readiness != widget.readiness) {
      _scheduleReport();
    }
  }

  void _scheduleReport() {
    if (_reported || _reportScheduled || widget.child == null) return;
    _reportScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reportScheduled = false;
      if (!mounted || _reported || widget.child == null) return;
      _reported = true;
      widget.readiness.reportFirstRouteFrame();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child ?? const SizedBox.shrink();
}

/// App-root overlay. The routed app is painted underneath from its first frame.
class IntroLaunchGate extends StatefulWidget {
  const IntroLaunchGate({
    required this.readiness,
    required this.child,
    this.onFadeStarted,
    super.key,
  });

  final IntroLaunchReadiness readiness;
  final Widget child;
  @visibleForTesting
  final VoidCallback? onFadeStarted;

  @override
  State<IntroLaunchGate> createState() => _IntroLaunchGateState();
}

class _IntroLaunchGateState extends State<IntroLaunchGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: IntroTimeline.crossFade,
  )..addStatusListener(_onFadeStatus);
  bool _fadeStarted = false;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    widget.readiness.addListener(_tryFade);
    _tryFade();
  }

  @override
  void didUpdateWidget(covariant IntroLaunchGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.readiness != widget.readiness) {
      oldWidget.readiness.removeListener(_tryFade);
      widget.readiness.addListener(_tryFade);
      _tryFade();
    }
  }

  void _tryFade() {
    if (_fadeStarted || !widget.readiness.canFade) return;
    _fadeStarted = true;
    widget.onFadeStarted?.call();
    _fade.forward();
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _visible = false);
    }
  }

  @override
  void dispose() {
    widget.readiness.removeListener(_tryFade);
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_visible)
          Positioned.fill(
            child: FadeTransition(
              key: const ValueKey('intro-overlay'),
              opacity: ReverseAnimation(_fade),
              child: const AbsorbPointer(child: DelwaIntroScene()),
            ),
          ),
      ],
    );
  }
}

/// The fixed night field, skyline, pale lockup, tagline and gold rule.
class DelwaIntroScene extends StatefulWidget {
  const DelwaIntroScene({super.key});

  @override
  State<DelwaIntroScene> createState() => _DelwaIntroSceneState();
}

class _DelwaIntroSceneState extends State<DelwaIntroScene>
    with TickerProviderStateMixin {
  late final AnimationController _timeline = AnimationController(
    vsync: this,
    duration: IntroTimeline.animationSettled,
  )..forward();
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: IntroTimeline.skylineBreathHalfCycle,
  );
  Timer? _breathTimer;
  bool _breathing = false;

  static const _fieldColors = <Color>[
    Color(0xFF011664),
    Color(0xFF031669),
    Color(0xFF051668),
    Color(0xFF031061),
    Color(0xFF030957),
    Color(0xFF05064E),
    Color(0xFF08094D),
    Color(0xFF08002E),
    Color(0xFF070027),
    Color(0xFF05001E),
  ];
  static const _fieldStops = <double>[
    0.00,
    0.10,
    0.20,
    0.30,
    0.40,
    0.50,
    0.60,
    0.82,
    0.90,
    1.00,
  ];
  static const _taglineInk = Color(0xFFFFFDF7);
  static const _ruleInk = Color(0xFFD4A233);

  double _progressAt(double milliseconds, Duration start, Duration end) {
    final raw =
        ((milliseconds - start.inMilliseconds) /
                (end.inMilliseconds - start.inMilliseconds))
            .clamp(0.0, 1.0);
    return Curves.easeOutCubic.transform(raw);
  }

  @override
  void initState() {
    super.initState();
    _breathTimer = Timer(IntroTimeline.skylineBreathDelay, () {
      if (!mounted) return;
      setState(() => _breathing = true);
      _breath.repeat(reverse: true);
    });
  }

  @override
  void dispose() {
    _breathTimer?.cancel();
    _timeline.dispose();
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_timeline, _breath]),
      builder: (context, _) => _buildScene(context),
    );
  }

  Widget _buildScene(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final height = size.height;
    final elapsedMs =
        (_timeline.value * IntroTimeline.animationSettled.inMilliseconds)
            .clamp(
              0.0,
              IntroTimeline.animationSettled.inMilliseconds.toDouble(),
            )
            .toDouble();

    final skylineProgress = _progressAt(
      elapsedMs,
      IntroTimeline.skylineIn,
      IntroTimeline.skylineSettled,
    );
    final lockupProgress = _progressAt(
      elapsedMs,
      IntroTimeline.lockupIn,
      IntroTimeline.lockupSettled,
    );
    final taglineProgress = _progressAt(
      elapsedMs,
      IntroTimeline.taglineIn,
      IntroTimeline.taglineSettled,
    );
    final ruleProgress = _progressAt(
      elapsedMs,
      IntroTimeline.ruleIn,
      IntroTimeline.animationSettled,
    );

    final lockupTop = height * 0.185;
    final taglineScale = MediaQuery.textScalerOf(context);
    final taglineScaleFactor = taglineScale.scale(21.0) / 21.0;
    // Keep the one-line tagline within the compact frame at extreme text
    // scales. FittedBox below scales down only when the width requires it.
    final taglineLayoutScale = taglineScaleFactor.clamp(1.0, 2.0);
    final taglineLineHeight = 21.0 * taglineLayoutScale;
    final ruleTop = (height * 0.625).floorToDouble();
    final taglineCenterY = ruleTop - taglineLineHeight / 2 - 11;
    final taglineTop = taglineCenterY - taglineLineHeight / 2;
    final lockupMaxHeight = (taglineTop - lockupTop - 12)
        .clamp(0.0, height)
        .toDouble();
    final lockupWidth = (width * 0.703)
        .clamp(0.0, lockupMaxHeight * (720 / 843))
        .toDouble();
    final lockupHeight = lockupWidth * (843 / 720);
    final ruleHeight = 1.0;
    final ruleWidth = width * 0.149;
    final skylineHeight = width * (265 / 1080);
    final skylineBottom = height * 0.21;
    final breathAlpha = _breathing
        ? 0.85 + 0.15 * Curves.easeInOut.transform(_breath.value)
        : 1.0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: _fieldColors,
                  stops: _fieldStops,
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: skylineBottom,
            height: skylineHeight,
            child: Opacity(
              key: const ValueKey('intro-skyline-opacity'),
              opacity: skylineProgress * breathAlpha,
              child: Transform.translate(
                offset: Offset(0, 24 * (1 - skylineProgress)),
                child: RepaintBoundary(
                  key: const ValueKey('intro-skyline-boundary'),
                  child: Image.asset(
                    IntroAssets.skyline,
                    key: const ValueKey('intro-skyline-image'),
                    width: width,
                    height: skylineHeight,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.low,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: (width - lockupWidth) / 2,
            top: lockupTop,
            width: lockupWidth,
            height: lockupHeight,
            child: Opacity(
              opacity: lockupProgress,
              child: Transform.scale(
                key: const ValueKey('intro-lockup-scale'),
                scale: 0.94 + 0.06 * lockupProgress,
                child: Image.asset(
                  IntroAssets.lockup,
                  key: const ValueKey('intro-lockup-image'),
                  width: lockupWidth,
                  height: lockupHeight,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.low,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: taglineTop,
            height: taglineLineHeight,
            child: Opacity(
              opacity: taglineProgress,
              child: Transform.translate(
                key: const ValueKey('intro-tagline-translate'),
                offset: Offset(0, 8 * (1 - taglineProgress)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        AppLocalizations.of(context).splashTagline,
                        key: const ValueKey('intro-tagline-text'),
                        maxLines: 1,
                        softWrap: false,
                        textScaler: taglineScale,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          height: 1,
                          color: _taglineInk,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: (width - ruleWidth) / 2,
            top: ruleTop,
            width: ruleWidth,
            height: ruleHeight,
            child: Transform.scale(
              key: const ValueKey('intro-gold-rule-scale'),
              scaleX: ruleProgress,
              child: const ColoredBox(
                key: ValueKey('intro-gold-rule'),
                color: _ruleInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
