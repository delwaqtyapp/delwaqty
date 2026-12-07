import 'package:flutter/material.dart';

/// The surface the whole app sits on: one value that decides what the
/// background field is, what a glass panel is tinted with, how much it blurs,
/// and what colour content has to be to read on it.
///
/// Why this exists: the app's surface was flat white, and white is what the
/// owner rejected on Dec 8 01:25. Two candidate fields were put in front of him
/// the same night - a deep saturated field and a soft light one - and until he
/// picks, every panel drawn against either one is provisional. Rather than
/// paint each screen twice, the field is data here and every panel reads it, so
/// the choice is one value and not a redraw per screen.
///
/// The rule for a screen: it does not name a colour for its surface or for its
/// glass. It asks for [GlassFieldData.of] and paints with what it gets. A
/// literal colour for a surface in a screen is the bug this file removes.
@immutable
class GlassFieldData {
  const GlassFieldData({
    required this.kind,
    required this.background,
    required this.panelTint,
    required this.panelBorder,
    required this.blur,
    required this.contentPrimary,
    required this.contentSecondary,
    required this.scrim,
  });

  final GlassFieldKind kind;

  /// Painted once, behind every route. Replaces the scaffold's flat colour.
  final Gradient background;

  /// What a glass panel's fill is, before any per-panel override.
  /// Null means "keep the panel's historical default", which is how this file
  /// can land without moving a single pixel until the owner picks a field.
  final Color? panelTint;

  /// The hairline a glass panel is outlined with.
  final Color? panelBorder;

  /// Backdrop blur in logical pixels. Null means the panel's own default.
  final double? blur;

  /// Text and icons on the field itself (not on a panel).
  final Color contentPrimary;

  /// Supporting text on the field: captions, timestamps, hints.
  final Color contentSecondary;

  /// The wash behind a sheet or dialog so the live page reads through it.
  final Color scrim;

  /// Deep and saturated: a violet field with light text and white-tinted glass.
  static const GlassFieldData deep = GlassFieldData(
    kind: GlassFieldKind.deep,
    background: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[Color(0xFF1B1033), Color(0xFF2B1558), Color(0xFF130A26)],
      stops: <double>[0.0, 0.55, 1.0],
    ),
    panelTint: Color(0x2EFFFFFF),
    panelBorder: Color(0x38FFFFFF),
    blur: 22,
    contentPrimary: Color(0xFFF7F3FF),
    contentSecondary: Color(0xFFC7BCE6),
    scrim: Color(0x660B0616),
  );

  /// Soft light: the same structure on a pale lilac field with dark content.
  /// Kept as the alternative the owner has not ruled out yet.
  static const GlassFieldData softLight = GlassFieldData(
    kind: GlassFieldKind.softLight,
    background: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[Color(0xFFF6F1FF), Color(0xFFE9E1FA), Color(0xFFF9F6FF)],
      stops: <double>[0.0, 0.5, 1.0],
    ),
    panelTint: Color(0xB8FFFFFF),
    panelBorder: Color(0x1F2B1558),
    blur: 16,
    contentPrimary: Color(0xFF1B1033),
    contentSecondary: Color(0xFF5B5470),
    scrim: Color(0x33130A26),
  );

  /// The app as it stands today: the scaffold's own surface, panels on the
  /// color scheme's default tint. Landing this file with [current] set here
  /// changes no pixels anywhere; picking a field is then one value.
  static const GlassFieldData flatWhite = GlassFieldData(
    kind: GlassFieldKind.flatWhite,
    background: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[Color(0xFFFFFBFE), Color(0xFFFFFBFE)],
    ),
    panelTint: null,
    panelBorder: null,
    blur: null,
    contentPrimary: Color(0xFF1B1033),
    contentSecondary: Color(0xFF5B5470),
    scrim: Color(0x33130A26),
  );

  /// The field in force. Until the owner picks, this is the app as it stands
  /// today, so the structure lands without moving pixels; swapping it to
  /// [deep] or [softLight] is the whole change.
  static const GlassFieldData current = flatWhite;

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

/// Paints the field behind its child. A screen puts this around its content
/// instead of giving its Scaffold a colour, so the field shows through the
/// page's own transparent glass.
class GlassFieldBackground extends StatelessWidget {
  const GlassFieldBackground({required this.child, this.data, super.key});

  final Widget child;
  final GlassFieldData? data;

  @override
  Widget build(BuildContext context) {
    final GlassFieldData field = data ?? GlassFieldData.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: field.background),
      child: child,
    );
  }
}
