import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_colors.dart';

double _contrast(Color foreground, Color background) {
  final foregroundLuminance = foreground.computeLuminance();
  final backgroundLuminance = background.computeLuminance();
  final lighter = foregroundLuminance > backgroundLuminance
      ? foregroundLuminance
      : backgroundLuminance;
  final darker = foregroundLuminance > backgroundLuminance
      ? backgroundLuminance
      : foregroundLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  test('status chip text/fill tokens retain their measured AA contrast', () {
    final expected =
        <
          String,
          ({
            Color textLight,
            Color fillLight,
            Color textDark,
            Color fillDark,
            double lightRatio,
            double darkRatio,
          })
        >{
          'success': (
            textLight: AppColors.statusChipSuccessTextLight,
            fillLight: AppColors.statusChipSuccessFillLight,
            textDark: AppColors.statusChipSuccessTextDark,
            fillDark: AppColors.statusChipSuccessFillDark,
            lightRatio: 6.996,
            darkRatio: 4.788,
          ),
          'warning': (
            textLight: AppColors.statusChipWarningTextLight,
            fillLight: AppColors.statusChipWarningFillLight,
            textDark: AppColors.statusChipWarningTextDark,
            fillDark: AppColors.statusChipWarningFillDark,
            lightRatio: 7.635,
            darkRatio: 5.855,
          ),
          'error': (
            textLight: AppColors.statusChipErrorTextLight,
            fillLight: AppColors.statusChipErrorFillLight,
            textDark: AppColors.statusChipErrorTextDark,
            fillDark: AppColors.statusChipErrorFillDark,
            lightRatio: 5.747,
            darkRatio: 5.130,
          ),
          'neutral': (
            textLight: AppColors.statusChipNeutralTextLight,
            fillLight: AppColors.statusChipNeutralFillLight,
            textDark: AppColors.statusChipNeutralTextDark,
            fillDark: AppColors.statusChipNeutralFillDark,
            lightRatio: 8.662,
            darkRatio: 7.613,
          ),
        };

    for (final entry in expected.entries) {
      final pair = entry.value;
      final lightRatio = _contrast(pair.textLight, pair.fillLight);
      final darkRatio = _contrast(pair.textDark, pair.fillDark);

      expect(
        lightRatio,
        closeTo(pair.lightRatio, 0.001),
        reason: '${entry.key} light token pair drifted from its measured ratio',
      );
      expect(
        darkRatio,
        closeTo(pair.darkRatio, 0.001),
        reason: '${entry.key} dark token pair drifted from its measured ratio',
      );
      expect(
        lightRatio,
        greaterThanOrEqualTo(4.5),
        reason:
            '${entry.key} light text must meet WCAG AA normal-text contrast',
      );
      expect(
        darkRatio,
        greaterThanOrEqualTo(4.5),
        reason: '${entry.key} dark text must meet WCAG AA normal-text contrast',
      );
    }
  });
}
