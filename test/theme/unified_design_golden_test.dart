import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_elevation.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';
import '../support/shipped_currency_unit.dart';

/// Unified-design Batch 1 showcase goldens (owner-approved proposals 1–3):
/// default [GlassCard] (radius 24 + [AppElevation.shadowCard]), a primary
/// button with the V2 brand gradient, a price in the tabular price style,
/// and one order-status chip. Rendered AR + EN, light, at 360dp.
Widget _showcase({required String locale}) {
  final isAr = locale == 'ar';
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: Locale(locale),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.d16),
          child: GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isAr ? 'بيتزا خضار' : 'Veggie Pizza',
                  style: AppTextStyles.titleMedium,
                ),
                const SizedBox(height: AppSpacing.d8),
                Text(
                  isAr ? 'بيتزا طازجة بالخضار من مطعم بيتزا هب، تُجهَّز الآن.' : 'Fresh veggie pizza from Pizza Hub, being prepared now.',
                  style: AppTextStyles.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.d12),
                Text(
                  isAr ? '85.00 $shippedArabicCurrencyUnit' : 'EGP 85.00',
                  style: AppTextStyles.price,
                ),
                const SizedBox(height: AppSpacing.d12),
                Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.d12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        AppColors.brandGradientStart,
                        AppColors.brandGradientEnd,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(
                      AppSpacing.radiusButton,
                    ),
                    boxShadow: AppElevation.shadowGlow,
                  ),
                  child: Text(
                    isAr ? 'اطلب الآن' : 'Order now',
                    style: AppTextStyles.labelLarge.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.d12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.orderInTransit.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(
                        AppSpacing.radiusPill,
                      ),
                      border: Border.all(
                        color: AppColors.orderInTransit.withValues(alpha: 0.4),
                        width: 0.5,
                      ),
                    ),
                    child: Text(
                      isAr ? 'في الطريق' : 'In transit',
                      style: AppTextStyles.labelSmall.copyWith(
                        color: AppColors.orderInTransit,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 700, 800],
      materialIcons: true,
    );
  });

  for (final locale in ['ar', 'en']) {
    testWidgets('unified design showcase golden ($locale)', (tester) async {
      setGoldenViewport(tester, size: const Size(360, 640));
      await tester.pumpWidget(_showcase(locale: locale));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(GlassCard),
        matchesGoldenFile('goldens/unified_design_$locale.png'),
      );
    });
  }
}
