import 'package:flutter/material.dart';

/// Elevation tokens for the Delwaqty platform.
///
/// **There are no drop shadows in this system.** Depth comes from two things
/// only: the blur of the content behind a surface, and the surface itself
/// being lighter than what is under it. A dark halo under a card, a button or
/// a control is a defect, not a style.
///
/// These tokens are kept so existing call sites compile, and every one of them
/// now resolves to an empty shadow list. The numeric constants are Material
/// `elevation` values only; they must not be turned back into [BoxShadow]s.
abstract final class AppElevation {
  // ---------------------------------------------------------------------------
  // Elevation Values (in logical pixels) — Material elevation only.
  // ---------------------------------------------------------------------------

  /// No elevation — 0px.
  static const double none = 0;

  /// Extra small elevation — 1px.
  static const double xs = 1;

  /// Small elevation — 2px.
  static const double sm = 2;

  /// Medium elevation — 4px.
  static const double md = 4;

  /// Large elevation — 8px.
  static const double lg = 8;

  /// Extra large elevation — 12px.
  static const double xl = 12;

  // ---------------------------------------------------------------------------
  // Shadow Definitions — deliberately empty.
  // ---------------------------------------------------------------------------

  /// No shadow. The only correct value in this system.
  static const List<BoxShadow> shadowNone = <BoxShadow>[];

  /// Kept for compatibility; resolves to no shadow.
  static const List<BoxShadow> shadowXs = shadowNone;

  /// Kept for compatibility; resolves to no shadow.
  static const List<BoxShadow> shadowSm = shadowNone;

  /// Kept for compatibility; resolves to no shadow.
  static const List<BoxShadow> shadowMd = shadowNone;

  /// Kept for compatibility; resolves to no shadow.
  static const List<BoxShadow> shadowLg = shadowNone;

  /// Kept for compatibility; resolves to no shadow.
  static const List<BoxShadow> shadowXl = shadowNone;

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// Returns the [BoxShadow] list for a given elevation level.
  ///
  /// Always empty: a shadow is never the answer. Surfaces get depth from the
  /// backdrop blur behind them and from being lighter than their background.
  static List<BoxShadow> shadowsFor(double elevation) => shadowNone;

  /// Returns a [BoxDecoration] with the given optional [color] and
  /// [borderRadius]. No shadow is attached, ever.
  static BoxDecoration decoration({
    required double elevation,
    Color? color,
    BorderRadiusGeometry? borderRadius,
  }) {
    return BoxDecoration(color: color, borderRadius: borderRadius);
  }
}
