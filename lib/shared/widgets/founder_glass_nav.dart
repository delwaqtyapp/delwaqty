import 'dart:ui';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';

/// The customer bottom bar the founder asked for on 17 Dec, replacing the
/// black bar of 2026-12-17 that he cancelled.
///
/// No black anywhere: a blur of the last [barHeight] of the page, a fill of the
/// theme's own surface at [lightFillAlpha] or [darkFillAlpha], and an 8dp fade at the top edge so the
/// content passes under the bar instead of being cut by a frame. No card,
/// no border, no labels. The four destinations are the app's own modules and
/// the app's own icons; a destination that is selected is drawn in the app
/// ink, the rest are dimmed to the same ink at low alpha. One red dot on the
/// orders destination while an order needs the customer.
///
/// Kept as its own widget, beside the cancelled [FounderBottomNav], so the
/// frame can be rendered and shown before the shell is switched over.
class FounderNavDestination {
  const FounderNavDestination({
    required this.id,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selectedIcon,
    this.selected = false,
    this.showDot = false,
  });

  /// Stable name for this destination. The bar keys the destination
  /// `founder-nav-<id>` and its dot `founder-nav-<id>-dot`, which is how a
  /// test taps a destination by name instead of by position.
  final String id;

  /// The outline icon, drawn when this destination is not the current one.
  final IconData icon;

  /// The filled twin, drawn when it is. Null keeps the outline icon.
  final IconData? selectedIcon;
  final String label;
  final bool selected;
  final bool showDot;
  final VoidCallback onTap;
}

class FounderGlassNav extends StatelessWidget {
  const FounderGlassNav({required this.destinations, super.key});

  /// The bar's destinations, in the shell's order. For the customer app that
  /// is home, cart, orders, profile - the order the approved render shows.
  final List<FounderNavDestination> destinations;

  /// The fill's alpha, per theme, measured rather than chosen: see [build].
  ///
  /// Dark needs 0.14 and no less - 0.12 leaves the orders icon at 2.99:1 over a
  /// bright card, 0.14 puts it at 3.04:1. Light stays at 0.06: the same test
  /// only clears 3:1 at 0.40, which is the grey box this bar was asked to stop
  /// being, and the ceiling there is the unselected ink's own 0.6 alpha, not
  /// the fill.
  static const double lightFillAlpha = 0.06;
  static const double darkFillAlpha = 0.14;

  /// Height of the fade at the top edge, inside [barHeight].
  static const double topFade = 8;

  /// The unselected ink's alpha, per theme. Light needs the heavier 0.75 to
  /// hold its icons over saturated content; dark clears the same bar at 0.6 and
  /// keeps it, because a heavier ink there reads as a different weight beside
  /// the selected icon rather than as the same icon, unselected.
  static const double lightUnselectedAlpha = 0.75;
  static const double darkUnselectedAlpha = 0.6;

  /// Height of the glass above the system inset.
  ///
  /// 64dp, and the height of the bar is not the height of the target: the cell
  /// is 64dp tall because the bar is, and a destination is as wide as a
  /// quarter of the screen, so the tappable box is well over the 48dp a
  /// finger needs even when the text scale changes nothing here.
  static const double barHeight = 64;

  /// The app ink, and the same ink lifted for the dark theme.
  static const Color lightInk = Color(0xFF1C1430);
  static const Color darkInk = Color(0xFFF4F1FF);
  static const Color dot = Color(0xFFF04468);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? darkInk : lightInk;

    // The fill over the blur, both themes, and it is here for two measured
    // reasons rather than taste: it carries the [topFade] fade at the top edge
    // (a fade is a gradient of paint; a mask over a BackdropFilter puts the
    // filter inside a saveLayer where it filters that layer's empty backdrop,
    // and the frame comes back sharp), and it lifts the ink off saturated
    // content, where the unselected icons sat under the 3:1 a non-text element
    // should hold.
    final tint = Theme.of(context).colorScheme.surface
        .withValues(alpha: isDark ? darkFillAlpha : lightFillAlpha);

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [tint.withValues(alpha: 0), tint, tint],
              stops: const [0, topFade / barHeight, 1],
            ),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: barHeight,
              child: Row(
                children: [
                  for (final d in destinations)
                    Expanded(
                      child: _Destination(
                        key: ValueKey('founder-nav-${d.id}'),
                        destination: d,
                        ink: ink,
                        unselectedAlpha: isDark
                            ? darkUnselectedAlpha
                            : lightUnselectedAlpha,
                        onTap: d.onTap,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Destination extends StatelessWidget {
  const _Destination({
    super.key,
    required this.destination,
    required this.ink,
    required this.unselectedAlpha,
    required this.onTap,
  });

  final FounderNavDestination destination;
  final Color ink;
  final double unselectedAlpha;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selected = destination.selected;
    final icon = selected
        ? (destination.selectedIcon ?? destination.icon)
        : destination.icon;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        // The cell, not the icon box: the dot's offsets below are measured
        // from the bar's top edge and the destination's leading edge, and a
        // Stack that shrank to the icon put the dot at the bottom of the bar.
        child: SizedBox.expand(
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                icon,
                size: 24,
                // Selected is the filled twin in the app ink; the rest are the
                // outline icon in the same ink at 0.6, so "selected" reads as a
                // solid shape and the others read as lines.
                color: selected ? ink : ink.withValues(alpha: unselectedAlpha),
              ),
              if (destination.showDot)
                PositionedDirectional(
                  top: AppSpacing.d20,
                  start: AppSpacing.d28,
                  child: Container(
                    key: ValueKey('founder-nav-${destination.id}-dot'),
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: FounderGlassNav.dot,
                      shape: BoxShape.circle,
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
