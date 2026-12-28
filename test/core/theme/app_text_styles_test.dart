import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all typography tokens name Cairo explicitly', () {
    final tokens = <TextStyle>[
      AppTextStyles.displayLarge,
      AppTextStyles.displayMedium,
      AppTextStyles.displaySmall,
      AppTextStyles.headlineLarge,
      AppTextStyles.headlineMedium,
      AppTextStyles.headlineSmall,
      AppTextStyles.titleLarge,
      AppTextStyles.titleMedium,
      AppTextStyles.titleSmall,
      AppTextStyles.bodyLarge,
      AppTextStyles.bodyMedium,
      AppTextStyles.bodySmall,
      AppTextStyles.labelLarge,
      AppTextStyles.labelMedium,
      AppTextStyles.labelSmall,
      AppTextStyles.labelXSmall,
      AppTextStyles.price,
      AppTextStyles.priceHero,
    ];

    expect(tokens, hasLength(18));
    expect(tokens.map((style) => style.fontFamily), everyElement('Cairo'));
  });

  test('AppTheme fontFamily override applies over Cairo token defaults', () {
    final theme = AppTheme.lightTheme(fontFamily: 'AlternateFamily');

    expect(theme.textTheme.bodyMedium?.fontFamily, 'AlternateFamily');
    expect(theme.textTheme.headlineLarge?.fontFamily, 'AlternateFamily');
    expect(theme.appBarTheme.titleTextStyle?.fontFamily, 'AlternateFamily');
    expect(theme.chipTheme.labelStyle?.fontFamily, 'AlternateFamily');
  });
}
