import 'package:flutter/material.dart';

import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

/// The field a screen sits on: a scene, a scrim over it, and the values its
/// panels and ink are painted with.
///
/// The owner named the login screen as the reference on Dec 8 01:37 and then
/// said twice that the glass was not transparent enough. Both hold: the
/// structure is the login's (a scene, a scrim, panels floating on it, read from
/// lib/shared/widgets/auth/auth_kit.dart:129-206), and the fill is measured
/// against the field rather than copied from the login's near-opaque 0.93.
/// How a panel fill is chosen, and it is one clause: **the fill is always
/// darker than the field, and darker still when the ink is light.**
///
/// That is what makes a panel read as glass instead of fog. A white fill on a
/// light field hides the scene and washes out at once; a white fill on a dark
/// field is worse - measured 2.04:1 for light ink on the mid-grey panel it
/// produces, a legibility failure rather than a taste question. The numbers
/// below were read off pixels over the login scenes (light_nile, scene_1) with
/// the login structure and the field's blur in force; a third field is worked
/// out the same way.
///
/// Two kinds of number appear in this file and they are not interchangeable:
/// panel colours, separations and the 2.04 are pixel readings from a rendered
/// probe; the ink ratios are composite arithmetic over those readings. Where
/// the two disagree slightly - primary ink computes to about 10.5:1 on the
/// light panel and reads 8.56:1 on the rendered pixels - the reading is what
/// shipped, because it includes the blur and the scene showing through. Do not
/// correct a reading to arithmetic without re-rendering.
const double kFlatWhitePanelAlpha = 0.40;

/// The same rule for ink, and it is the same sentence: **ink is chosen against
/// the panel it sits on, not against the page.** The light field's secondary
/// ink was picked for a near-white panel (6.37:1 there) and measured 4.17:1 on
/// the violet 0.24 panel, below AA for body text. It is now 0xFF443C5A, which
/// measures 6.03:1 on that panel and 7.79:1 on the page beside it. Primary ink
/// was already safe: 8.56:1 on the panel, 9.25:1 on the dark field's.

/// The surface the app sits on: a scene, a scrim over it, and the fill its
/// panels are painted with.
///
/// Why this exists: the surface was flat white, and white is what the owner
/// rejected on Dec 8 01:25. The structure is the login's, read from
/// lib/shared/widgets/auth/auth_kit.dart:129-206 — a photographic scene, a
/// white scrim gradient over it, and panels floating on that. The field is data
/// here, so a screen never names a surface colour and the choice is one value.
@immutable
class GlassFieldData {
  const GlassFieldData({
    required this.kind,
    required this.sceneAsset,
    required this.scrim,
    required this.baseColor,
    required this.panelAlpha,
    required this.panelBlur,
    required this.panelFillColor,
    required this.panelBorder,
    required this.contentPrimary,
    required this.contentSecondary,
    required this.scrimOverBarrier,
  });

  final GlassFieldKind kind;

  /// The scene painted behind everything. Null keeps the app's own colour.
  final String? sceneAsset;

  /// The gradient laid over the scene, top to bottom. The login's scrim, values
  /// and stops included (auth_kit.dart:178-197).
  final Gradient? scrim;

  /// Painted under the scene: the login's own scaffold colours (143-144).
  final Color baseColor;

  /// The panel fill's alpha. Chosen by the rule above, measured per field.
  final double panelAlpha;

  /// Backdrop blur for panels on this field. Measured: over the pale scene the
  /// light field needs 20 to read; over the dark scene 16 is enough.
  final double panelBlur;

  /// The colour a panel's fill is drawn in, before [panelAlpha].
  final Color panelFillColor;

  final Color? panelBorder;

  /// Text and icons directly on the field.
  final Color contentPrimary;

  /// Supporting text on the field.
  final Color contentSecondary;

  /// The wash behind a sheet or dialog.
  final Color scrimOverBarrier;

  /// The app as it stands today: the scaffold's own surface, panels on the
  /// color scheme's default tint. Landing this file with [current] set here
  /// changes no pixels; picking a field is one value.
  ///
  /// This row is the legacy baseline and not an instance of the rule above:
  /// white 0.40 on a near-white field is exactly the fog that rule exists to
  /// replace. It is here so the app keeps its exact pixels until a field is
  /// picked, and it is not a candidate for one.
  static const GlassFieldData flatWhite = GlassFieldData(
    kind: GlassFieldKind.flatWhite,
    sceneAsset: null,
    scrim: null,
    baseColor: Color(0xFFFFFBFE),
    panelAlpha: kFlatWhitePanelAlpha,
    panelBlur: 16,
    panelFillColor: Color(0xFFFFFFFF),
    panelBorder: null,
    contentPrimary: Color(0xFF1B1033),
    contentSecondary: Color(0xFF5B5470),
    scrimOverBarrier: Color(0x33130A26),
  );

  /// The login's structure on its dark scene: scrim 0x1A12062E → 0x8C12062E →
  /// 0xB312062E at stops 0, 0.45, 1, over the scene and the 0xFF1A0B3D base.
  static const GlassFieldData deep = GlassFieldData(
    kind: GlassFieldKind.deep,
    sceneAsset: null,
    scrim: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[Color(0x1A12062E), Color(0x8C12062E), Color(0xB312062E)],
      stops: <double>[0.0, 0.45, 1.0],
    ),
    baseColor: Color(0xFF1A0B3D),
    panelAlpha: 0.50,
    panelBlur: 16,
    panelFillColor: Color(0xFF12062E),
    panelBorder: Color(0x38FFFFFF),
    contentPrimary: Color(0xFFF7F3FF),
    contentSecondary: Color(0xFFC7BCE6),
    scrimOverBarrier: Color(0x660B0616),
  );

  /// The same structure on the light scene, with two measured departures from
  /// the login's own values: the scrim is weakened to 0x33FFFFFF →
  /// 0x66FFFFFF → 0x8CFFFFFF so the photo is visible behind the glass (the
  /// login's 0xB3-0xC7 washes the field to 0.93 luminance and nothing reads as
  /// glass on it), and the hairline is violet at 60% because on that field the
  /// edge, not the fill, is what separates a panel: measured 3.82:1 against
  /// the panel, where a white fill moves the luminance by 0.006.
  static const GlassFieldData softLight = GlassFieldData(
    kind: GlassFieldKind.softLight,
    sceneAsset: null,
    scrim: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[Color(0x33FFFFFF), Color(0x66FFFFFF), Color(0x8CFFFFFF)],
    ),
    baseColor: Color(0xFFF1EBFF),
    panelAlpha: 0.24,
    panelBlur: 20,
    panelFillColor: Color(0xFF5B3DF0),
    panelBorder: Color(0x992B1558),
    contentPrimary: Color(0xFF1B1033),
    contentSecondary: Color(0xFF443C5A),
    scrimOverBarrier: Color(0x33130A26),
  );

  /// The field in force. Until the owner picks, this is the app as it stands
  /// today, so the structure lands without moving pixels.
  static const GlassFieldData current = flatWhite;

  /// The same field with a different panel alpha: one value, nothing else
  /// moved.
  GlassFieldData withPanelAlpha(double alpha) => GlassFieldData(
    kind: kind,
    sceneAsset: sceneAsset,
    scrim: scrim,
    baseColor: baseColor,
    panelAlpha: alpha,
    panelBlur: panelBlur,
    panelFillColor: panelFillColor,
    panelBorder: panelBorder,
    contentPrimary: contentPrimary,
    contentSecondary: contentSecondary,
    scrimOverBarrier: scrimOverBarrier,
  );

  /// The scene the login would show for this brightness. The field does not
  /// carry its own art: the approved scenes are the login's.
  String sceneFor(Brightness brightness) => AuthKit.sceneFor(brightness);

  /// A theme whose chrome stops painting its own surface, so the field shows
  /// through the app bar and the bottom bar. A scene behind a white bar reads
  /// as a bug, not a style.
  ThemeData applyTo(ThemeData base) {
    if (kind == GlassFieldKind.flatWhite) return base;
    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: Colors.transparent,
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        foregroundColor: contentPrimary,
      ),
      bottomAppBarTheme: const BottomAppBarThemeData(
        color: Colors.transparent,
        elevation: 0,
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
    );
  }

  static GlassFieldData of(BuildContext context) {
    final GlassFieldScope? scope = context
        .dependOnInheritedWidgetOfExactType<GlassFieldScope>();
    return scope?.data ?? current;
  }
}

enum GlassFieldKind { flatWhite, deep, softLight }

/// Makes a field available to everything below it. Routes are wrapped once, at
/// the app level, so a screen never has to know which field is in force.
class GlassFieldScope extends InheritedWidget {
  const GlassFieldScope({required this.data, required super.child, super.key});

  final GlassFieldData data;

  @override
  bool updateShouldNotify(GlassFieldScope oldWidget) => oldWidget.data != data;
}

/// Paints the field behind its child: base colour, the login's scene, then the
/// scrim. A screen puts this around its content instead of giving its Scaffold
/// a colour.
class GlassFieldBackground extends StatelessWidget {
  const GlassFieldBackground({required this.child, this.data, super.key});

  final Widget child;
  final GlassFieldData? data;

  @override
  Widget build(BuildContext context) {
    final GlassFieldData field = data ?? GlassFieldData.of(context);
    if (field.kind == GlassFieldKind.flatWhite) return child;
    final Brightness brightness = Theme.of(context).brightness;
    return ColoredBox(
      color: field.baseColor,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.asset(
            field.sceneFor(brightness),
            cacheWidth:
                (MediaQuery.sizeOf(context).width *
                        MediaQuery.devicePixelRatioOf(context))
                    .round()
                    .clamp(480, 900),
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => ColoredBox(color: field.baseColor),
          ),
          if (field.scrim case final Gradient scrim)
            DecoratedBox(decoration: BoxDecoration(gradient: scrim)),
          child,
        ],
      ),
    );
  }
}

/// The fill, blur and hairline a chrome surface takes on a field: a nav bar, a
/// menu panel, a dialog, a floating control. Null when no field is in force, so
/// every caller keeps the values it has always painted and the app as it stands
/// does not move.
class GlassChrome {
  const GlassChrome({
    required this.fill,
    required this.blur,
    required this.border,
  });

  final Color fill;
  final double blur;
  final Color border;
}

GlassChrome? glassChromeOf(BuildContext context) {
  final GlassFieldData field = GlassFieldData.of(context);
  if (field.kind == GlassFieldKind.flatWhite) return null;
  return GlassChrome(
    fill: field.panelFillColor.withValues(alpha: field.panelAlpha),
    blur: field.panelBlur,
    border: field.panelBorder ?? const Color(0x24FFFFFF),
  );
}
