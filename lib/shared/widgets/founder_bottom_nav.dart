import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The Founder-approved customer bottom navigation (image 2026-12-17):
/// a full-width black bar with a real backdrop blur -- the page behind
/// it stays visible, blurred -- and five wide, filled, rounded, glossy
/// white icons drawn to match the image: home, search lens, chat
/// bubble, face (account), menu. A red dot sits on the home icon while
/// unread notifications exist. The bar brightens while the page scrolls
/// (top hairline + icon halos follow scroll velocity) and settles back
/// at rest. The same black bar renders in light and dark themes.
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
            return ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: lightMode
                      ? HomeGlass.founderNavBlurLight
                      : HomeGlass.founderNavBlur,
                  sigmaY: lightMode
                      ? HomeGlass.founderNavBlurLight
                      : HomeGlass.founderNavBlur,
                ),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: HomeGlass.founderNavTint,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        height: 1,
                        color: HomeGlass.founderNavEdge.withValues(
                          alpha: 0.14 + 0.5 * effectiveGlow,
                        ),
                      ),
                      SafeArea(
                        top: false,
                        child: SizedBox(
                          height: HomeGlass.founderNavHeight - 1,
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
          height: HomeGlass.founderNavHeight - 1,
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                CustomPaint(
                  key: anchorKey,
                  size: const Size(30, 30),
                  painter: _FounderIconPainter(
                    icon: icon,
                    isSelected: isSelected,
                    glow: glow,
                    lightMode: lightMode,
                  ),
                ),
                if (showDot)
                  // End side, not start: in the approved image the dot
                  // sits above the home roof's centre-side slope (the
                  // slope facing the middle of the bar), slightly
                  // overlapping the roof edge. `end` mirrors with
                  // direction, so the dot stays on the centre side in
                  // both RTL (home at the right) and LTR.
                  const PositionedDirectional(
                    end: -2,
                    top: -2,
                    child: SizedBox(
                      key: ValueKey('founder-nav-home-dot'),
                      width: 9,
                      height: 9,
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
      ),
    );
  }
}

/// Draws one bar icon in a 30x30 box: a filled, rounded shape with a
/// glossy white gradient (bright top, silver bottom) like the approved
/// image, plus a soft halo while the scroll glow is up. Idle icons use
/// the same gradient at reduced alpha; the selected icon is full
/// white. Light mode flattens the gradient and drops the halo.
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

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 30;
    canvas.scale(scale);

    final alpha = isSelected ? 1.0 : HomeGlass.founderNavIconIdleAlpha;
    final fill = Paint()
      ..style = PaintingStyle.fill
      ..shader = lightMode
          ? null
          : const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                HomeGlass.founderNavIconTop,
                HomeGlass.founderNavIconBottom,
              ],
            ).createShader(const Rect.fromLTWH(0, 0, 30, 30))
      ..color = HomeGlass.founderNavIconTop.withValues(alpha: alpha);
    // A shader ignores Paint.color, so idle dimming rides on a layer:
    // draw at full gloss, then the layer alpha applies when idle.
    final needsLayer = !isSelected;
    if (needsLayer) {
      canvas.saveLayer(
        const Rect.fromLTWH(0, 0, 30, 30),
        Paint()..color = Colors.white.withValues(alpha: alpha),
      );
    }

    if (glow > 0 && !lightMode) {
      final halo = Paint()
        ..style = PaintingStyle.fill
        ..color = Colors.white.withValues(alpha: 0.45 * glow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.save();
      canvas.translate(15, 15);
      canvas.scale(1.18);
      canvas.translate(-15, -15);
      _drawShape(canvas, halo, halo: true);
      canvas.restore();
    }

    _drawShape(canvas, fill);
    _drawGloss(canvas);
    if (needsLayer) canvas.restore();
  }

  void _drawGloss(Canvas canvas) {
    if (lightMode) return;
    canvas.save();
    canvas.clipPath(_clipPath());
    final gloss = Paint()
      ..color = Colors.white.withValues(alpha: 0.30)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    canvas.drawOval(const Rect.fromLTWH(6, 1, 18, 9), gloss);
    canvas.restore();
  }

  Path _clipPath() {
    switch (icon) {
      case FounderNavIcon.home:
        return _homePath();
      case FounderNavIcon.search:
        return Path()
          ..addOval(Rect.fromCircle(center: Offset(13.6, 13.6), radius: 8.6));
      case FounderNavIcon.chat:
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(3.4, 4.6, 23.2, 16.4),
              const Radius.circular(5.5),
            ),
          )
          ..addPath(_chatTail(), Offset.zero);
      case FounderNavIcon.face:
        return Path()
          ..addRRect(_eyePill(9.2))
          ..addRRect(_eyePill(16.2));
      case FounderNavIcon.menu:
        return Path()
          ..addRRect(_menuBar(6.2))
          ..addRRect(_menuBar(12.8))
          ..addRRect(_menuBar(19.4));
    }
  }

  void _drawShape(Canvas canvas, Paint fill, {bool halo = false}) {
    switch (icon) {
      case FounderNavIcon.home:
        canvas.drawPath(_homePath(), fill);
      case FounderNavIcon.search:
        canvas.drawCircle(const Offset(13.6, 13.6), 8.6, fill);
        final handle = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.8
          ..strokeCap = StrokeCap.round
          ..shader = fill.shader
          ..color = fill.color;
        canvas.drawLine(
          const Offset(19.6, 19.6),
          const Offset(25.2, 25.2),
          handle,
        );
      case FounderNavIcon.chat:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.4, 4.6, 23.2, 16.4),
            const Radius.circular(5.5),
          ),
          fill,
        );
        canvas.drawPath(_chatTail(), fill);
        if (!halo) {
          final ink = Paint()
            ..style = PaintingStyle.fill
            ..color = const Color(0xFF1A1A1E).withValues(alpha: 0.85);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(8.2, 9.4, 12.4, 2.7),
              const Radius.circular(1.35),
            ),
            ink,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(8.2, 14.2, 8.2, 2.7),
              const Radius.circular(1.35),
            ),
            ink,
          );
        }
      case FounderNavIcon.face:
        canvas.drawRRect(_eyePill(9.2), fill);
        canvas.drawRRect(_eyePill(16.2), fill);
        final smile = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.6
          ..strokeCap = StrokeCap.round
          ..shader = fill.shader
          ..color = fill.color;
        canvas.drawArc(
          Rect.fromCircle(center: Offset(15, 14.6), radius: 8.2),
          0.35,
          math.pi - 0.7,
          false,
          smile,
        );
      case FounderNavIcon.menu:
        canvas.drawRRect(_menuBar(6.2), fill);
        canvas.drawRRect(_menuBar(12.8), fill);
        canvas.drawRRect(_menuBar(19.4), fill);
    }
  }

  Path _homePath() {
    return Path()
      ..moveTo(15, 3.8)
      ..lineTo(26.2, 13.6)
      ..lineTo(23.6, 13.6)
      ..lineTo(23.6, 25.4)
      ..quadraticBezierTo(23.6, 26.6, 22.4, 26.6)
      ..lineTo(7.6, 26.6)
      ..quadraticBezierTo(6.4, 26.6, 6.4, 25.4)
      ..lineTo(6.4, 13.6)
      ..lineTo(3.8, 13.6)
      ..close();
  }

  Path _chatTail() {
    return Path()
      ..moveTo(9, 20.4)
      ..lineTo(9, 26.6)
      ..quadraticBezierTo(9, 27.4, 9.8, 26.9)
      ..lineTo(15.6, 20.4)
      ..close();
  }

  RRect _eyePill(double x) {
    return RRect.fromRectAndRadius(
      Rect.fromLTWH(x, 4.8, 4.6, 7.4),
      const Radius.circular(2.3),
    );
  }

  RRect _menuBar(double y) {
    return RRect.fromRectAndRadius(
      Rect.fromLTWH(4.5, y, 21, 4.4),
      const Radius.circular(2.2),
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
