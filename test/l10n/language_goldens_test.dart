// Golden renders for the five new languages: the language picker, a
// money-text sample (wallet, commission, delivery fee, checkout,
// cash on delivery, plurals, selling-unit labels) and the intro
// settled frame in Russian and German. These are the screens where a
// wrong word, an overflowing German compound or a missing Cyrillic
// glyph would be seen first; the PNGs are reviewed by a person
// before they are committed (Golden regenerate workflow).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/units/selling_unit_labels.dart';
import 'package:delwaqty/core/units/selling_units.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';
import 'package:delwaqty/shared/widgets/language_picker.dart';

import '../helpers/golden_harness.dart';

Future<void> _loadFonts(WidgetTester tester) async {
  await loadGoldenFonts(cairoWeights: const [400, 600, 700, 800]);
  final noto = FontLoader('NotoSansCyrillic');
  for (final w in const [400, 700, 800]) {
    noto.addFont(rootBundle.load('fonts/NotoSansCyrillic-$w.ttf'));
  }
  await noto.load();
  await drainSystemFontsChange(tester);
}

Widget _app(String code, Widget home) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: Locale(code),
    theme: AppTheme.lightTheme(),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
}

void main() {
  const codes = ['ru', 'de', 'uk', 'it', 'pl'];

  for (final code in codes) {
    testWidgets('language picker $code', (tester) async {
      await _loadFonts(tester);
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _app(
          code,
          Scaffold(
            body: LanguagePickerList(
              selection: LocaleSelection(
                locale: Locale(code),
                isManual: true,
                needsFirstRunChoice: false,
              ),
              onPickLanguage: (_) {},
              onPickPhone: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(LanguagePickerList),
        matchesGoldenFile('goldens/language_picker_$code.png'),
      );
    });

    testWidgets('money text sample $code', (tester) async {
      await _loadFonts(tester);
      setGoldenViewport(tester);
      await tester.pumpWidget(
        _app(
          code,
          Scaffold(
            body: Builder(
              builder: (context) {
                final l10n = AppLocalizations.of(context);
                final theme = Theme.of(context);
                Widget row(String label, String value) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(child: Text(label)),
                          Text(
                            value,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    );
                return SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.walletBalance,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        row(l10n.commission, '7%'),
                        row(l10n.deliveryFee, '25 EGP'),
                        row(l10n.cashOnDelivery, '205 EGP'),
                        row(l10n.itemCount(5), l10n.orderConfirmed),
                        row(
                          sellingUnitLabel(
                            l10n,
                            const SellingUnitConfig(
                              id: 'u',
                              kind: SellingUnitKind.weight,
                              grams: 1000,
                            ),
                          ),
                          sellingUnitMoneyPreview(l10n, 50, 200),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () {},
                          child: Text(l10n.checkout),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/money_text_$code.png'),
      );
    });
  }

  for (final code in const ['ru', 'de']) {
    testWidgets('intro settled frame $code', (tester) async {
      await _loadFonts(tester);
      setGoldenViewport(tester, size: const Size(390, 844));
      await tester.pumpWidget(_app(code, const DelwaIntroScene()));
      final ctx = tester.element(find.byType(DelwaIntroScene));
      await tester.runAsync(
        () => precacheImage(const AssetImage(IntroAssets.scene), ctx),
      );
      var elapsed = Duration.zero;
      while (elapsed < const Duration(milliseconds: 4600)) {
        await tester.pump(const Duration(milliseconds: 200));
        elapsed += const Duration(milliseconds: 200);
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump();
      await expectLater(
        find.byType(DelwaIntroScene),
        matchesGoldenFile('goldens/intro_$code.png'),
      );
    });
  }
}
