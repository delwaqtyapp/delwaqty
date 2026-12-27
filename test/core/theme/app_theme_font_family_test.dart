import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, TextStyle?> _themeTextSurfaces(ThemeData theme) {
  final text = theme.textTheme;
  final noStates = <WidgetState>{};
  final input = theme.inputDecorationTheme;
  final dialog = theme.dialogTheme;
  final snackBar = theme.snackBarTheme;
  final tabs = theme.tabBarTheme;
  final listTile = theme.listTileTheme;
  final bottomNavigation = theme.bottomNavigationBarTheme;

  return {
    'textTheme.displayLarge': text.displayLarge,
    'textTheme.displayMedium': text.displayMedium,
    'textTheme.displaySmall': text.displaySmall,
    'textTheme.headlineLarge': text.headlineLarge,
    'textTheme.headlineMedium': text.headlineMedium,
    'textTheme.headlineSmall': text.headlineSmall,
    'textTheme.titleLarge': text.titleLarge,
    'textTheme.titleMedium': text.titleMedium,
    'textTheme.titleSmall': text.titleSmall,
    'textTheme.bodyLarge': text.bodyLarge,
    'textTheme.bodyMedium': text.bodyMedium,
    'textTheme.bodySmall': text.bodySmall,
    'textTheme.labelLarge': text.labelLarge,
    'textTheme.labelMedium': text.labelMedium,
    'textTheme.labelSmall': text.labelSmall,
    'appBar.titleTextStyle': theme.appBarTheme.titleTextStyle,
    'filledButton.textStyle': theme.filledButtonTheme.style?.textStyle?.resolve(
      noStates,
    ),
    'elevatedButton.textStyle': theme.elevatedButtonTheme.style?.textStyle
        ?.resolve(noStates),
    'outlinedButton.textStyle': theme.outlinedButtonTheme.style?.textStyle
        ?.resolve(noStates),
    'textButton.textStyle': theme.textButtonTheme.style?.textStyle?.resolve(
      noStates,
    ),
    'segmentedButton.textStyle': theme.segmentedButtonTheme.style?.textStyle
        ?.resolve(noStates),
    'chip.labelStyle': theme.chipTheme.labelStyle,
    'chip.secondaryLabelStyle': theme.chipTheme.secondaryLabelStyle,
    'tooltip.textStyle': theme.tooltipTheme.textStyle,
    // AppTheme leaves these styles unset, so Material resolves them from the
    // theme text styles. If a surface-specific style is added later, this list
    // checks it instead of silently falling back.
    'inputDecoration.labelStyle': input.labelStyle ?? text.bodyLarge,
    'inputDecoration.floatingLabelStyle':
        input.floatingLabelStyle ?? text.bodyLarge,
    'inputDecoration.hintStyle': input.hintStyle ?? text.bodyLarge,
    'inputDecoration.helperStyle': input.helperStyle ?? text.bodySmall,
    'inputDecoration.errorStyle': input.errorStyle ?? text.bodySmall,
    'inputDecoration.counterStyle': input.counterStyle ?? text.bodySmall,
    'dialog.titleTextStyle': dialog.titleTextStyle ?? text.headlineSmall,
    'dialog.contentTextStyle': dialog.contentTextStyle ?? text.bodyMedium,
    'snackBar.contentTextStyle': snackBar.contentTextStyle ?? text.bodyMedium,
    'tabBar.labelStyle': tabs.labelStyle ?? text.titleSmall,
    'tabBar.unselectedLabelStyle': tabs.unselectedLabelStyle ?? text.titleSmall,
    'listTile.titleTextStyle': listTile.titleTextStyle ?? text.bodyLarge,
    'listTile.subtitleTextStyle': listTile.subtitleTextStyle ?? text.bodyMedium,
    'listTile.leadingAndTrailingTextStyle':
        listTile.leadingAndTrailingTextStyle ?? text.labelSmall,
    'bottomNavigationBar.selectedLabelStyle':
        bottomNavigation.selectedLabelStyle ?? text.bodySmall,
    'bottomNavigationBar.unselectedLabelStyle':
        bottomNavigation.unselectedLabelStyle ?? text.bodySmall,
    'popupMenu.textStyle': theme.popupMenuTheme.textStyle ?? text.titleMedium,
  };
}

void _expectThemeFontFamily(ThemeData theme, String family) {
  for (final surface in _themeTextSurfaces(theme).entries) {
    expect(
      surface.value,
      isNotNull,
      reason: '${surface.key} must resolve a style',
    );
    expect(
      surface.value!.fontFamily,
      family,
      reason: '${surface.key} must resolve to the theme font family',
    );
  }
}

/// This extends the #1795 app-bar and chip checks to every text surface that
/// AppTheme configures or leaves to the shared TextTheme.
void main() {
  final themes = <String, ThemeData>{
    'light': AppTheme.lightTheme(),
    'dark': AppTheme.darkTheme(),
  };

  themes.forEach((name, theme) {
    test('$name: the app bar title carries the theme family and fallback', () {
      expect(theme.appBarTheme.titleTextStyle?.fontFamily, 'Cairo');
      expect(
        theme.appBarTheme.titleTextStyle?.fontFamilyFallback,
        theme.textTheme.titleLarge?.fontFamilyFallback,
      );
    });

    test('$name: both chip label styles carry the theme family', () {
      expect(theme.chipTheme.labelStyle?.fontFamily, 'Cairo');
      expect(theme.chipTheme.secondaryLabelStyle?.fontFamily, 'Cairo');
    });

    test('$name: every text surface resolves to the theme family', () {
      _expectThemeFontFamily(theme, AppTextStyles.defaultFontFamily);
    });
  });

  test('all AppTextStyles tokens carry their default family', () {
    final styles = <String, TextStyle>{
      'displayLarge': AppTextStyles.displayLarge,
      'displayMedium': AppTextStyles.displayMedium,
      'displaySmall': AppTextStyles.displaySmall,
      'headlineLarge': AppTextStyles.headlineLarge,
      'headlineMedium': AppTextStyles.headlineMedium,
      'headlineSmall': AppTextStyles.headlineSmall,
      'titleLarge': AppTextStyles.titleLarge,
      'titleMedium': AppTextStyles.titleMedium,
      'titleSmall': AppTextStyles.titleSmall,
      'bodyLarge': AppTextStyles.bodyLarge,
      'bodyMedium': AppTextStyles.bodyMedium,
      'bodySmall': AppTextStyles.bodySmall,
      'labelLarge': AppTextStyles.labelLarge,
      'labelMedium': AppTextStyles.labelMedium,
      'labelSmall': AppTextStyles.labelSmall,
      'labelXSmall': AppTextStyles.labelXSmall,
      'price': AppTextStyles.price,
      'priceHero': AppTextStyles.priceHero,
    };

    for (final token in styles.entries) {
      expect(
        token.value.fontFamily,
        AppTextStyles.defaultFontFamily,
        reason: 'AppTextStyles.${token.key} must carry the default family',
      );
    }
  });

  // Negative control: the family must follow the argument, not be hard-coded.
  test('the family follows the caller, it is not hard-coded', () {
    final theme = AppTheme.lightTheme(fontFamily: 'NotACairoFamily');
    expect(theme.appBarTheme.titleTextStyle?.fontFamily, 'NotACairoFamily');
    expect(theme.chipTheme.labelStyle?.fontFamily, 'NotACairoFamily');
    expect(theme.chipTheme.secondaryLabelStyle?.fontFamily, 'NotACairoFamily');
    _expectThemeFontFamily(theme, 'NotACairoFamily');
  });

  testWidgets('FilterChip label uses the app theme family', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: Center(
            child: FilterChip(
              label: const Text('All'),
              selected: true,
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(FilterChip),
        matching: find.byType(RichText),
      ),
    );
    expect(paragraph.text.style?.fontFamily, AppFontFamily.cairo);
  });
}
