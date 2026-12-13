import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// AppTextStyles' statics carry no fontFamily. Where one is installed into the
/// theme as a component style - AppBar title, chip labels - it replaces the
/// ambient text style outright, so the family has to be named there or the
/// label silently falls back to the system font. These cases pin that.
void main() {
  final themes = <String, ThemeData>{
    'light': AppTheme.lightTheme(fontFamily: 'Cairo'),
    'dark': AppTheme.darkTheme(fontFamily: 'Cairo'),
  };

  themes.forEach((name, theme) {
    test('$name: the app bar title carries the theme family', () {
      expect(theme.appBarTheme.titleTextStyle?.fontFamily, 'Cairo');
    });

    test('$name: both chip label styles carry the theme family', () {
      expect(theme.chipTheme.labelStyle?.fontFamily, 'Cairo');
      expect(theme.chipTheme.secondaryLabelStyle?.fontFamily, 'Cairo');
    });
  });

  // Negative control: the family must follow the argument, not be hard-coded.
  // If someone "fixes" this by writing 'Cairo' into the styles, these go red.
  test('the family follows the caller, it is not hard-coded', () {
    final theme = AppTheme.lightTheme(fontFamily: 'NotACairoFamily');
    expect(theme.appBarTheme.titleTextStyle?.fontFamily, 'NotACairoFamily');
    expect(theme.chipTheme.labelStyle?.fontFamily, 'NotACairoFamily');
    expect(theme.chipTheme.secondaryLabelStyle?.fontFamily, 'NotACairoFamily');
  });
}
