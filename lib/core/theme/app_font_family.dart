/// The font family every text style in the platform is drawn with.
///
/// This lives in its own file rather than beside [AppTheme] because
/// [AppTextStyles] has to name the family on every token, and `app_theme.dart`
/// already imports `app_text_styles.dart`. Naming the family at the token is
/// what keeps a style drawable when it is painted outside a `Text` - an AppBar
/// title, a tooltip, a chip label - where nothing hands it a family.
abstract final class AppFontFamily {
  /// Cairo: the brand face, loaded from `assets/fonts` in every app.
  ///
  /// It carries the Arabic-Indic digits (U+0660..U+0669) in every weight the
  /// theme uses (300-900), which is what lets a price written in them be read.
  static const String cairo = 'Cairo';
}
