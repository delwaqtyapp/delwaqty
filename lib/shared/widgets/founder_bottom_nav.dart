import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The Founder-approved customer bottom navigation (image 2026-12-17,
/// ChatGPT 15-point fix list applied): a full-width black bar
/// (rgba(0,0,0,0.82)) with a real backdrop blur (22px on the content
/// behind it, never on the icons; the list's 110% saturation is
/// dropped -- Flutter has no colour-matrix backdrop filter and a
/// saturation overlay measured hue-dependent, see the build method)
/// and five
/// filled, rounded icons drawn to the image: home (white, door cut
/// out), search lens, chat bubble (lines cut out), face (narrow oval
/// eyes, asymmetric spiral mouth), menu (three capsules). Display
/// sizes at 390dp: menu 20x17, face 20x22, chat/search/home 20x20,
/// each drawn in a 24-unit viewBox; icon centres sit at
/// 47/122/195/268/344 (9.5dp horizontal padding + equal slots), the
/// bar is 69dp tall with the icon centre 30dp from its top, and the
/// system bottom inset stays separate below the 69. A 6dp #F04468 dot
/// sits physically at left:-3/top:-3 of the home icon box while
/// unread notifications exist. No top hairline: the scroll glow shows
/// only as a faint halo around the icons. The same black bar renders
/// in light and dark themes.
///
/// Order is start-to-end (home first), so RTL puts home on the right
/// exactly as in the approved image and LTR mirrors it.

enum FounderNavIcon { home, search, chat, face, menu }

/// Turns scroll deltas into a 0..1 glow value. Pure logic, unit-tested
/// without a widget tree: [addScrollDelta] raises the glow with scroll
/// velocity, [decay] lets it fall back to rest.
class ScrollGlowTracker {
  double _velocity = 0;

  /// Current glow, 0 (at rest) to 1 (fast scroll).
  double glow = 0;

  /// Scroll velocity (logical px/s) that counts as full glow.
  static const double fullGlowVelocity = 1400;

  /// Decay time constant: the glow falls to ~37% every 180ms once the
  /// scroll stops, so it settles in about half a second.
  static const double decayTauMs = 180;

  void addScrollDelta(double deltaPx, Duration elapsed) {
    if (elapsed <= Duration.zero) return;
    final v = deltaPx.abs() / elapsed.inMicroseconds * 1e6;
    _velocity = _velocity * 0.65 + v * 0.35;
    glow = (_velocity / fullGlowVelocity).clamp(0.0, 1.0);
  }

  void decay(Duration elapsed) {
    if (glow == 0) return;
    final factor = math.exp(-elapsed.inMilliseconds / decayTauMs);
    _velocity *= factor;
    glow = (_velocity / fullGlowVelocity).clamp(0.0, 1.0);
    if (glow < 0.01) {
      glow = 0;
      _velocity = 0;
    }
  }
}

/// Frame budget for the bar's adaptive light mode. The backdrop blur is
/// the bar's dominant raster cost; when frames run long the bar drops
/// to a lighter blur and loses its glow halos instead of taxing a weak
/// device. Thresholds (documented, unit-tested):
/// - enter light mode when the median frame total span over the last
///   [founderNavLightModeMinFrames] frames exceeds 20ms (sustained
///   below ~50fps);
/// - leave it when the median over at least 40 frames falls under
///   11ms, so a transient jank burst cannot latch the light mode on.
const int founderNavLightModeMinFrames = 20;
const int founderNavLightModeExitFrames = 40;
const Duration founderNavLightModeEnterMedian = Duration(milliseconds: 20);
const Duration founderNavLightModeExitMedian = Duration(milliseconds: 11);

bool founderNavLightModeNext({
  required bool current,
  required List<Duration> totalSpans,
}) {
  if (!current) {
    if (totalSpans.length < founderNavLightModeMinFrames) return false;
    return _median(totalSpans) > founderNavLightModeEnterMedian;
  }
  if (totalSpans.length < founderNavLightModeExitFrames) return true;
  return _median(totalSpans) >= founderNavLightModeExitMedian;
}

Duration _median(List<Duration> spans) {
  final sorted = [...spans]..sort();
  return sorted[sorted.length ~/ 2];
}

class FounderBottomNav extends ConsumerWidget {
  const FounderBottomNav({
    super.key,
    required this.selectedModuleId,
    required this.onBranchSelected,
    required this.onMenuTap,
    required this.onChatTap,
    required this.glowListenable,
    required this.lightModeListenable,
  });

  /// Id of the module whose branch is open ('home', 'search',
  /// 'profile'), or null when a branch without a bar destination is
  /// open. Chat and menu are actions, never selected.
  final String? selectedModuleId;

  /// Called with a branch module id ('home', 'search', 'profile').
  final ValueChanged<String> onBranchSelected;

  /// Called with the menu button's global rect so the side menu can
  /// burst from the tapped button.
  final ValueChanged<Rect> onMenuTap;

  final VoidCallback onChatTap;

  /// Scroll glow 0..1, driven by the shell's scroll listener.
  final ValueListenable<double> glowListenable;

  /// Adaptive light mode (lighter blur, no halos) for weak devices.
  final ValueListenable<bool> lightModeListenable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final unread = ref.watch(unreadCountStreamProvider).value ?? 0;
    final menuKey = GlobalKey();

    return ValueListenableBuilder<bool>(
      valueListenable: lightModeListenable,
      builder: (context, lightMode, _) {
        return ValueListenableBuilder<double>(
          valueListenable: glowListenable,
          builder: (context, glow, _) {
            final effectiveGlow = lightMode ? 0.0 : glow;
            final blur = ImageFilter.blur(
              sigmaX: lightMode
                  ? HomeGlass.founderNavBlurLight
                  : HomeGlass.founderNavBlur,
              sigmaY: lightMode
                  ? HomeGlass.founderNavBlurLight
                  : HomeGlass.founderNavBlur,
            );
            // Backdrop layer: blur + tint. The BackdropFilter sits
            // directly under the ClipRect with no intermediate
            // layer: any saveLayer wrapper around it (a
            // ColorFiltered, say) starves the filter of the page
            // behind the bar, the blur samples nothing, and busy
            // content shows through the tint sharp -- the
            // checkerboard blur test pins this structure. The fix
            // list's 110% saturation is dropped: Flutter offers no
            // colour-matrix backdrop filter (ImageFilter.matrix is
            // geometric), and a BlendMode.saturation overlay
            // measured hue-dependent with luminance contamination
            // in the attempt-2 lab; at 18% transmission its visible
            // contribution is small. The icons paint above the tint
            // inside the same DecoratedBox, never filtered.
            return ClipRect(
              child: BackdropFilter(
                filter: blur,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: HomeGlass.founderNavTint,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HomeGlass.founderNavHorizontalPadding,
                        ),
                        child: SizedBox(
                          height: HomeGlass.founderNavHeight,
                          child: Row(
                            children: [
                              Expanded(
                                child: _NavButton(
                                  buttonKey: const ValueKey('founder-nav-home'),
                                  icon: FounderNavIcon.home,
                                  label: l10n.home,
                                  isSelected: selectedModuleId == 'home',
                                  showDot: unread > 0,
                                  glow: effectiveGlow,
                                  lightMode: lightMode,
                                  onTap: () => onBranchSelected('home'),
                                ),
                              ),
                              Expanded(
                                child: _NavButton(
                                  buttonKey: const ValueKey(
                                    'founder-nav-search',
                                  ),
                                  icon: FounderNavIcon.search,
                                  label: l10n.search,
                                  isSelected: selectedModuleId == 'search',
                                  glow: effectiveGlow,
                                  lightMode: lightMode,
                                  onTap: () => onBranchSelected('search'),
                                ),
                              ),
                              Expanded(
                                child: _NavButton(
                                  buttonKey: const ValueKey('founder-nav-chat'),
                                  icon: FounderNavIcon.chat,
                                  label: l10n.supportChat,
                                  isSelected: false,
                                  glow: effectiveGlow,
                                  lightMode: lightMode,
                                  onTap: onChatTap,
                                ),
                              ),
                              Expanded(
                                child: _NavButton(
                                  buttonKey: const ValueKey(
                                    'founder-nav-profile',
                                  ),
                                  icon: FounderNavIcon.face,
                                  label: l10n.profile,
                                  isSelected: selectedModuleId == 'profile',
                                  glow: effectiveGlow,
                                  lightMode: lightMode,
                                  onTap: () => onBranchSelected('profile'),
                                ),
                              ),
                              Expanded(
                                child: _NavButton(
                                  buttonKey: const ValueKey('founder-nav-menu'),
                                  anchorKey: menuKey,
                                  icon: FounderNavIcon.menu,
                                  label: l10n.menu,
                                  isSelected: false,
                                  glow: effectiveGlow,
                                  lightMode: lightMode,
                                  onTap: () {
                                    final box =
                                        menuKey.currentContext
                                                ?.findRenderObject()
                                            as RenderBox?;
                                    if (box == null || !box.hasSize) return;
                                    onMenuTap(
                                      box.localToGlobal(Offset.zero) & box.size,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // The system bottom inset is separate, below the
                      // 69dp bar; the tint and blur still cover it.
                      const SafeArea(top: false, child: SizedBox.shrink()),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Display size of each icon at the 390dp reference width (fix list
/// point 6). The full 69dp-tall slot stays the touch target.
Size _iconDisplaySize(FounderNavIcon icon) {
  switch (icon) {
    case FounderNavIcon.menu:
      return const Size(20, 17);
    case FounderNavIcon.face:
      return const Size(20, 22);
    case FounderNavIcon.chat:
    case FounderNavIcon.search:
    case FounderNavIcon.home:
      return const Size(20, 20);
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.glow,
    required this.lightMode,
    required this.onTap,
    this.showDot = false,
    this.anchorKey,
  });

  final Key buttonKey;
  final FounderNavIcon icon;
  final String label;
  final bool isSelected;
  final bool showDot;
  final double glow;
  final bool lightMode;
  final VoidCallback onTap;
  final GlobalKey? anchorKey;

  @override
  Widget build(BuildContext context) {
    final iconSize = _iconDisplaySize(icon);
    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      label: label,
      child: GestureDetector(
        key: buttonKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: HomeGlass.founderNavHeight,
          child: Stack(
            children: [
              Positioned(
                // Icon centre 30dp from the bar's top edge.
                top: HomeGlass.founderNavIconCenterTop - iconSize.height / 2,
                left: 0,
                right: 0,
                child: Center(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      CustomPaint(
                        key:
                            anchorKey ??
                            ValueKey('founder-nav-icon-${icon.name}'),
                        size: iconSize,
                        painter: _FounderIconPainter(
                          icon: icon,
                          isSelected: isSelected,
                          glow: glow,
                          lightMode: lightMode,
                        ),
                      ),
                      if (showDot)
                        // Physical left:-3/top:-3 of the home icon
                        // box (fix list point 13): the dot hangs off
                        // the icon's top-left corner without touching
                        // the house, identically in RTL and LTR.
                        const Positioned(
                          left: -3,
                          top: -3,
                          child: SizedBox(
                            key: ValueKey('founder-nav-home-dot'),
                            width: HomeGlass.founderNavDotSize,
                            height: HomeGlass.founderNavDotSize,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: HomeGlass.founderNavDot,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draws one bar icon in a 24-unit viewBox scaled to its display size:
/// a flat filled shape in the icon's fix-list colour (white when
/// selected) with a faint soft sheen -- no metallic gradient, no
/// violet tint, no strong shadow -- plus a faint halo while the
/// scroll glow is up. Chat lines and the home door are real cutouts
/// (Path.combine difference), so the blurred bar shows through them.
class _FounderIconPainter extends CustomPainter {
  const _FounderIconPainter({
    required this.icon,
    required this.isSelected,
    required this.glow,
    required this.lightMode,
  });

  final FounderNavIcon icon;
  final bool isSelected;
  final double glow;
  final bool lightMode;

  Color get _color {
    if (isSelected) return HomeGlass.founderNavIconSelected;
    switch (icon) {
      case FounderNavIcon.menu:
        return HomeGlass.founderNavIconMenu;
      case FounderNavIcon.face:
        return HomeGlass.founderNavIconFace;
      case FounderNavIcon.chat:
        return HomeGlass.founderNavIconChat;
      case FounderNavIcon.search:
        return HomeGlass.founderNavIconSearch;
      case FounderNavIcon.home:
        return HomeGlass.founderNavIconHome;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);

    if (glow > 0 && !lightMode) {
      final halo = Paint()
        ..style = PaintingStyle.fill
        ..color = _color.withValues(alpha: 0.38 * glow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5);
      canvas.save();
      canvas.translate(12, 12);
      canvas.scale(1.22);
      canvas.translate(-12, -12);
      _drawShape(canvas, halo, halo: true);
      canvas.restore();
    }

    final fill = Paint()
      ..style = PaintingStyle.fill
      ..color = _color;
    _drawShape(canvas, fill);
    _drawSheen(canvas);
  }

  void _drawSheen(Canvas canvas) {
    if (lightMode) return;
    canvas.save();
    canvas.clipPath(_clipPath());
    final sheen = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
    canvas.drawOval(const Rect.fromLTWH(4, 1.5, 16, 7), sheen);
    canvas.restore();
  }

  Path _clipPath() {
    switch (icon) {
      case FounderNavIcon.home:
        return _homePath();
      case FounderNavIcon.search:
        return Path()..addOval(
          Rect.fromCircle(center: const Offset(10.4, 10.4), radius: 7.9),
        );
      case FounderNavIcon.chat:
        return _chatPath();
      case FounderNavIcon.face:
        return Path()
          ..addRRect(_eyePill(6.9))
          ..addRRect(_eyePill(14.0));
      case FounderNavIcon.menu:
        return Path()
          ..addRRect(_menuBar(0.6))
          ..addRRect(_menuBar(9.2))
          ..addRRect(_menuBar(17.8));
    }
  }

  void _drawShape(Canvas canvas, Paint fill, {bool halo = false}) {
    switch (icon) {
      case FounderNavIcon.home:
        canvas.drawPath(_homePath(), fill);
      case FounderNavIcon.search:
        canvas.drawCircle(const Offset(10.4, 10.4), 7.9, fill);
        final handle = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.7
          ..strokeCap = StrokeCap.round
          ..color = fill.color;
        canvas.drawLine(
          const Offset(16.3, 16.3),
          const Offset(21.2, 21.2),
          handle,
        );
      case FounderNavIcon.chat:
        canvas.drawPath(_chatPath(), fill);
      case FounderNavIcon.face:
        canvas.drawRRect(_eyePill(6.9), fill);
        canvas.drawRRect(_eyePill(14.0), fill);
        final mouth = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.3
          ..strokeCap = StrokeCap.round
          ..color = fill.color;
        canvas.drawPath(_spiralMouth(), mouth);
      case FounderNavIcon.menu:
        canvas.drawRRect(_menuBar(0.6), fill);
        canvas.drawRRect(_menuBar(9.2), fill);
        canvas.drawRRect(_menuBar(17.8), fill);
    }
  }

  /// Wide-roof house with vertical walls; the arched door is cut out
  /// for real so the bar shows through it.
  Path _homePath() {
    final house = Path()
      ..moveTo(12, 2.6)
      ..lineTo(22.4, 10.8)
      ..lineTo(20.2, 10.8)
      ..lineTo(20.2, 20.6)
      ..quadraticBezierTo(20.2, 21.8, 19, 21.8)
      ..lineTo(5, 21.8)
      ..quadraticBezierTo(3.8, 21.8, 3.8, 20.6)
      ..lineTo(3.8, 10.8)
      ..lineTo(1.6, 10.8)
      ..close();
    final door = Path()
      ..moveTo(9.9, 21.8)
      ..lineTo(9.9, 15.4)
      ..quadraticBezierTo(9.9, 13.2, 12, 13.2)
      ..quadraticBezierTo(14.1, 13.2, 14.1, 15.4)
      ..lineTo(14.1, 21.8)
      ..close();
    return Path.combine(PathOperation.difference, house, door);
  }

  /// Wide bubble with a clear bottom tail; the two message lines are
  /// cut out for real (difference), never painted dark.
  Path _chatPath() {
    final bubble = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(1.6, 3.2, 20.8, 14.6),
          const Radius.circular(4.6),
        ),
      )
      ..moveTo(5.2, 17.2)
      ..lineTo(4.4, 22.6)
      ..quadraticBezierTo(4.3, 23.4, 5.1, 22.9)
      ..lineTo(11.4, 17.4)
      ..close();
    final lines = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(6.2, 7.4, 11.6, 2.7),
          const Radius.circular(1.35),
        ),
      )
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(6.2, 11.7, 7.8, 2.7),
          const Radius.circular(1.35),
        ),
      );
    return Path.combine(PathOperation.difference, bubble, lines);
  }

  /// Asymmetric spiral mouth from the reference image: the stroke
  /// starts high on the right, sweeps under and up the left, then
  /// curls inward to a small off-centre hook -- not a smile arc.
  Path _spiralMouth() {
    return Path()
      ..moveTo(17.4, 13.0)
      ..cubicTo(18.0, 17.2, 15.2, 20.9, 11.4, 20.9)
      ..cubicTo(7.8, 20.9, 5.3, 18.2, 5.9, 15.2)
      ..cubicTo(6.4, 12.6, 9.0, 11.3, 11.2, 12.2)
      ..cubicTo(13.1, 13.0, 13.4, 15.3, 12.0, 16.4);
  }

  RRect _eyePill(double x) {
    return RRect.fromRectAndRadius(
      Rect.fromLTWH(x, 2.2, 3.1, 7.6),
      const Radius.circular(1.55),
    );
  }

  RRect _menuBar(double y) {
    return RRect.fromRectAndRadius(
      Rect.fromLTWH(0, y, 24, 5.6),
      const Radius.circular(2.8),
    );
  }

  @override
  bool shouldRepaint(_FounderIconPainter oldDelegate) {
    return icon != oldDelegate.icon ||
        isSelected != oldDelegate.isSelected ||
        glow != oldDelegate.glow ||
        lightMode != oldDelegate.lightMode;
  }
}
