import 'dart:ui';

import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';

/// The customer bottom bar the founder asked for on 17 Dec, replacing the
/// black bar of 2026-12-17 that he cancelled.
///
/// No black anywhere: a light blur over the last [barHeight] of the page, a
/// glass tint that reads from the theme, and an 8dp fade at the top edge so
/// the content passes under the bar instead of being cut by a frame. No card,
/// no border, no labels. The four destinations are the app's own modules and
/// the app's own icons; a destination that is selected is drawn in the app
/// ink, the rest are dimmed to the same ink at low alpha. One red dot on the
/// orders destination while an order needs the customer.
///
/// Kept as its own widget, beside the cancelled [FounderBottomNav], so the
/// frame can be rendered and shown before the shell is switched over.
class FounderGlassNav extends StatelessWidget {
  const FounderGlassNav({
    required this.navModules,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.ordersIndex,
    this.showOrdersDot = false,
    super.key,
  });

  /// The bar's destinations, in the shell's order (home, orders, cart,
  /// profile for the customer app).
  final List<FeatureModule> navModules;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  /// Index of the orders destination, for the dot. Null draws no dot.
  final int? ordersIndex;
  final bool showOrdersDot;

  /// Height of the glass above the system inset.
  static const double barHeight = 72;

  /// Height of the fade at the top edge.
  static const double topFade = 8;

  /// The app ink, and the same ink lifted for the dark theme.
  static const Color lightInk = Color(0xFF1C1430);
  static const Color darkInk = Color(0xFFF4F1FF);
  static const Color dot = Color(0xFFF04468);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? darkInk : lightInk;
    // The tint is the theme's own surface at low alpha, so the bar is a
    // light frost in both themes and never a black slab.
    final tint = Theme.of(context).colorScheme.surface
        .withValues(alpha: isDark ? 0.42 : 0.58);

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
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
                  for (var i = 0; i < navModules.length; i++)
                    Expanded(
                      child: _Destination(
                        module: navModules[i],
                        selected: i == selectedIndex,
                        ink: ink,
                        showDot: showOrdersDot && i == ordersIndex,
                        onTap: () => onDestinationSelected(i),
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
    required this.module,
    required this.selected,
    required this.ink,
    required this.showDot,
    required this.onTap,
  });

  final FeatureModule module;
  final bool selected;
  final Color ink;
  final bool showDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icon = module.icon ?? Icons.circle_outlined;
    return Semantics(
      button: true,
      selected: selected,
      label: module.name(context),
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              icon,
              size: 24,
              // Selected is the app ink at full strength, the rest the same
              // ink dimmed: one glyph family, no second icon set.
              color: selected ? ink : ink.withValues(alpha: 0.42),
            ),
            if (showDot)
              PositionedDirectional(
                top: AppSpacing.d20,
                start: AppSpacing.d28,
                child: Container(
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
    );
  }
}
