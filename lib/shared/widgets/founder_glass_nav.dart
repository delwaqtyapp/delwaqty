import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';

/// The customer bottom bar: four tappable icons painted directly over the
/// page behind them. It has no background fill, blur, gradient, border or card.
/// The transparent 64dp layout slot preserves the shell and cart-pill geometry.
/// A red dot appears only when the caller sets [FounderNavDestination.showDot].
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

  /// The unselected icon opacity. These affect only icon ink; no background
  /// is painted beneath any destination.
  static const double lightUnselectedAlpha = 0.75;
  static const double darkUnselectedAlpha = 0.6;

  /// Height of the floating icon row above the system inset.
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

    return SafeArea(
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
                  isDark: isDark,
                  onTap: d.onTap,
                ),
              ),
          ],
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
    required this.isDark,
    required this.onTap,
  });

  final FounderNavDestination destination;
  final Color ink;
  final double unselectedAlpha;
  final bool isDark;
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
              // A one-dp glyph outline keeps the ink legible when a dark
              // photo scrolls beneath it, without adding a surface to the row.
              Icon(
                icon,
                size: 26,
                color: isDark
                    ? Colors.black.withValues(alpha: 0.8)
                    : Colors.white.withValues(alpha: 0.9),
              ),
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
