import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Clearance the customer shell reserves below a page's last sliver so content
/// never hides behind the customer bar. The customer bar is its own surface:
/// 64dp of glyph row plus the feathered band, resting on the system inset.
/// Callers add the device's bottom inset on top of this number.
///
/// This is deliberately NOT [kFloatingNavClearance] (100). That constant is
/// shared by nine driver and merchant call sites; the customer bar has a
/// different height and its own resting number, so it gets its own constant
/// and the shared one stays untouched.
const double kCustomerNavClearance = 120;

/// The customer bottom bar: four glyphs over a feathered band of blurred page.
///
/// There is no card, pill, panel, border or fill behind any item. What the
/// bar paints is the band: the page behind the glyphs, blurred at sigma 6 and
/// feathered over its top 8dp, with a light neutral veil on top of it. The
/// selected item is not boxed and not tinted: its glyph is the filled twin,
/// lit in the app's accent (violet on light, white on dark), with a soft glow
/// of that same colour. The rest are outline glyphs in the app ink over a
/// blurred halo of the opposite tone, which is what keeps them legible when a
/// saturated photo scrolls under them.
///
/// Geometry comes from the reference recording as a share of the screen width,
/// not from taste: on a 390dp screen the glyph is 25.5dp and its centre sits
/// 42dp above the bar's bottom edge.
///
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

  /// Height of the icon row above the system inset.
  ///
  /// 64dp, and the height of the bar is not the height of the target: the cell
  /// is 64dp tall because the bar is, and a destination is as wide as a
  /// quarter of the screen, so the tappable box is well over the 48dp a
  /// finger needs even when the text scale changes nothing here.
  static const double barHeight = 64;

  /// The feathered band, measured from the bar's bottom edge. 27dp tall, with
  /// its top 8dp fading the blur in and a sigma of 6.
  static const double bandHeight = 27;
  static const double bandFeather = 8;
  static const double bandSigma = 6;

  /// The glyph box, and the distance from the bar's bottom edge to the glyph's
  /// centre. Both are the reference recording's own numbers: 25.5dp and 42dp
  /// on a 390dp-wide screen (6.5% and 10.7% of the width).
  static const double glyphSize = 25.5;
  static const double glyphCentre = 42;

  /// The app ink, and the same ink lifted for the dark theme.
  static const Color lightInk = Color(0xFF333239);
  static const Color darkInk = Color(0xFFD9D7DE);

  /// The lit state: violet on light, white on dark. The glow is this same
  /// colour, so the selected glyph reads as emitting rather than as a shape on
  /// a surface.
  static const Color lightActive = Color(0xFF5B3DF0);
  static const Color darkActive = Color(0xFFFFFFFF);

  static const Color dot = Color(0xFFF04468);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: SizedBox(
        height: barHeight,
        child: Stack(
          children: [
            PositionedDirectional(
              start: 0,
              end: 0,
              bottom: 0,
              child: _Band(isDark: isDark),
            ),
            Row(
              children: [
                for (final d in destinations)
                  Expanded(
                    child: _Destination(
                      key: ValueKey('founder-nav-${d.id}'),
                      destination: d,
                      isDark: isDark,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The feathered blur band. It sits inside the bar's [SafeArea], so on a phone
/// with a home indicator it rests above the gesture area instead of behind it,
/// where nothing would be seen and no golden at inset 0 would catch it.
class _Band extends StatelessWidget {
  const _Band({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    // The veil is neutral in both themes: no lavender, no violet, no dark
    // scrim. It only lifts what the blur already shows.
    final veil = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.30);

    return SizedBox(
      height: FounderGlassNav.bandHeight,
      child: ShaderMask(
        // The mask feathers the blur itself, not just the veil. Without it the
        // band's top edge is a hard line drawn across the page.
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
          stops: [0, FounderGlassNav.bandFeather / FounderGlassNav.bandHeight],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: FounderGlassNav.bandSigma,
            sigmaY: FounderGlassNav.bandSigma,
          ),
          child: DecoratedBox(decoration: BoxDecoration(color: veil)),
        ),
      ),
    );
  }
}

class _Destination extends StatelessWidget {
  const _Destination({
    super.key,
    required this.destination,
    required this.isDark,
  });

  final FounderNavDestination destination;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final selected = destination.selected;
    final icon = selected
        ? (destination.selectedIcon ?? destination.icon)
        : destination.icon;

    final ink = isDark ? FounderGlassNav.darkInk : FounderGlassNav.lightInk;
    final active = isDark
        ? FounderGlassNav.darkActive
        : FounderGlassNav.lightActive;
    // Unselected glyphs get a halo of the opposite tone; the selected one
    // glows in its own colour.
    final halo = selected ? active : (isDark ? Colors.black : Colors.white);

    // The glyph's own box, and nothing wider. A Positioned with both start and
    // end stretches its child to the whole cell, which put the dot 33dp out at
    // the cell's edge instead of on the glyph's shoulder.
    const box = FounderGlassNav.glyphSize + 4;

    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: InkResponse(
        onTap: destination.onTap,
        radius: 28,
        child: SizedBox.expand(
          child: Align(
            alignment: Alignment.bottomCenter,
            // Centres the glyph box on glyphCentre above the bar's bottom
            // edge, whatever the cell height is.
            child: Padding(
              padding: const EdgeInsets.only(
                bottom: FounderGlassNav.glyphCentre - box / 2,
              ),
              child: SizedBox(
                width: box,
                height: box,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    _Glyph(
                      icon: icon,
                      colour: selected ? active : ink,
                      halo: halo,
                      selected: selected,
                      isDark: isDark,
                    ),
                    if (destination.showDot)
                      // The dot's corner sits on the glyph's own corner:
                      // 11.25dp right of the glyph's centre and 11.25dp above
                      // it, which is the shoulder in the approved render.
                      PositionedDirectional(
                        top: 0,
                        start: 0,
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
          ),
        ),
      ),
    );
  }
}

/// One glyph, drawn as stacked copies of the same icon: a wide soft glow, a
/// tight glow, a crisp 1.25dp ring of the opposite tone, and the icon itself.
/// The glows carry the selected colour or the unselected halo; the ring is
/// white on light and black on dark for all four. No surface is painted
/// underneath, so the glow and the ring are the only things separating the ink
/// from a card that scrolls past.
class _Glyph extends StatelessWidget {
  const _Glyph({
    required this.icon,
    required this.colour,
    required this.halo,
    required this.selected,
    required this.isDark,
  });

  final IconData icon;
  final Color colour;
  final Color halo;
  final bool selected;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    const size = FounderGlassNav.glyphSize;
    final wideAlpha = selected ? 0.55 : (isDark ? 0.85 : 0.92);
    final tightAlpha = selected ? 0.50 : (isDark ? 0.75 : 0.85);
    // Every glyph carries a reverse-tone ring. It is what keeps a violet glyph
    // legible over the app's own violet cards, where the selected one measured
    // 1.06:1 without it and the unselected ones 1.9-2.6:1 with a blurred halo.
    // It is an outline of the opposite tone, not a surface: no box, no scrim,
    // no new colour, and the ink colour is unchanged.
    final contrast = isDark ? Colors.black : Colors.white;

    return Stack(
      alignment: Alignment.center,
      children: [
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: selected ? 4 : 1.8,
            sigmaY: selected ? 4 : 1.8,
          ),
          child: Icon(
            icon,
            size: size,
            color: halo.withValues(alpha: wideAlpha),
          ),
        ),
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: selected ? 1.4 : 0.8,
            sigmaY: selected ? 1.4 : 0.8,
          ),
          child: Icon(
            icon,
            size: size,
            color: halo.withValues(alpha: tightAlpha),
          ),
        ),
        // One rule for all four glyphs: a crisp ring, not a blurred one.
        // Measured on the shipped frame, a blurred halo left the glyphs at
        // 1.9-2.6:1 over the violet card, because the blur spreads the alpha
        // thin. This one is unblurred, and it puts a solid opposite-tone edge
        // directly against the ink.
        //
        // The ring is 3.65dp larger than the glyph: a Material glyph's ink is
        // inset inside its em box (the home ink is 17.5dp wide in a 25.5dp
        // box, 0.686), so a size difference shows at 0.343x of itself on each
        // side. 3.65dp of size is 1.25dp of visible ring - thick enough to
        // read on a phone, where 0.75dp was a hairline.
        Icon(
          icon,
          size: size + 3.65,
          color: contrast.withValues(alpha: isDark ? 0.85 : 0.9),
        ),
        Icon(icon, size: size, color: colour),
      ],
    );
  }
}
