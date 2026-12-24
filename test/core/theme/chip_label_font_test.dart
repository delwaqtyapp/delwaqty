import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every chip label in the app inherits `chipTheme.labelStyle`, and that style
/// starts from `AppTextStyles.labelLarge`, a const TextStyle with no font
/// family. Without the family named on the chip theme, chips render in the
/// platform font while the rest of the screen is Cairo - which is how the
/// wallet top-up amounts came out in a different typeface from the screen
/// around them.
void main() {
  test('chip labels carry the app font, in both label roles', () {
    final theme = AppTheme.lightTheme(fontFamily: 'Cairo');
    expect(theme.chipTheme.labelStyle?.fontFamily, 'Cairo');
    expect(theme.chipTheme.secondaryLabelStyle?.fontFamily, 'Cairo');
  });

  test('the tooltip names it as well - the only other style built from scratch', () {
    // A bare TextStyle() anywhere in the theme drops the family; the tooltip's
    // was the last one in app_theme.dart.
    final theme = AppTheme.lightTheme(fontFamily: 'Cairo');
    expect(theme.tooltipTheme.textStyle?.fontFamily, 'Cairo');
  });

  test('the dark theme carries it too', () {
    final theme = AppTheme.darkTheme(fontFamily: 'Cairo');
    expect(theme.chipTheme.labelStyle?.fontFamily, 'Cairo');
    expect(theme.chipTheme.secondaryLabelStyle?.fontFamily, 'Cairo');
  });
}
