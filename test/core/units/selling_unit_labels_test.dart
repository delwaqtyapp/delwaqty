import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/units/selling_unit_labels.dart';
import 'package:delwaqty/core/units/selling_units.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  Future<AppLocalizations> l10nFor(WidgetTester tester, String code) async {
    late AppLocalizations l10n;
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(code),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            l10n = AppLocalizations.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return l10n;
  }

  SellingUnitConfig weight(int grams) => SellingUnitConfig(
        id: 'u',
        kind: SellingUnitKind.weight,
        grams: grams,
      );

  testWidgets('weight labels follow the UI language', (tester) async {
    final en = await l10nFor(tester, 'en');
    expect(sellingUnitLabel(en, weight(1000)), 'Kilo');
    expect(sellingUnitLabel(en, weight(1250)), 'Kilo and a quarter');
    expect(sellingUnitLabel(en, weight(2000)), '2 kilos');
    expect(sellingUnitLabel(en, weight(250)), '250 grams');

    final ru = await l10nFor(tester, 'ru');
    expect(sellingUnitLabel(ru, weight(1000)), 'Килограмм');
    expect(sellingUnitLabel(ru, weight(2000)), '2 кг');
    expect(sellingUnitLabel(ru, weight(250)), '250 г');

    final de = await l10nFor(tester, 'de');
    expect(sellingUnitLabel(de, weight(1500)), 'Eineinhalb Kilo');
  });

  testWidgets('money, pack, bundle and liter labels are localized',
      (tester) async {
    final en = await l10nFor(tester, 'en');
    expect(
      sellingUnitLabel(
        en,
        const SellingUnitConfig(
          id: 'u',
          kind: SellingUnitKind.money,
          amountEgp: 10,
        ),
      ),
      'For 10 EGP',
    );
    expect(
      sellingUnitLabel(
        en,
        const SellingUnitConfig(
          id: 'u',
          kind: SellingUnitKind.pack,
          itemCount: 6,
        ),
      ),
      'Pack of 6',
    );
    expect(
      sellingUnitLabel(
        en,
        const SellingUnitConfig(
          id: 'u',
          kind: SellingUnitKind.bundle,
          fixedPriceEgp: 7,
        ),
      ),
      'Bundle',
    );
    expect(
      sellingUnitLabel(
        en,
        const SellingUnitConfig(
          id: 'u',
          kind: SellingUnitKind.liter,
          liters: 2,
        ),
      ),
      '2.0 liters',
    );

    final uk = await l10nFor(tester, 'uk');
    expect(
      sellingUnitLabel(
        uk,
        const SellingUnitConfig(
          id: 'u',
          kind: SellingUnitKind.money,
          amountEgp: 25,
        ),
      ),
      'За 25 EGP',
    );
  });

  testWidgets('money weight preview uses the localized measure words',
      (tester) async {
    final en = await l10nFor(tester, 'en');
    expect(sellingUnitMoneyPreview(en, 10, 200), '≈ 50 g');
    final ru = await l10nFor(tester, 'ru');
    expect(sellingUnitMoneyPreview(ru, 10, 200), '≈ 50 г');
    expect(sellingUnitMoneyPreview(ru, 400, 200), '≈ 2 кг');
  });

  testWidgets('a merchant custom label still wins in every language',
      (tester) async {
    final de = await l10nFor(tester, 'de');
    expect(
      sellingUnitLabel(
        de,
        const SellingUnitConfig(
          id: 'u',
          kind: SellingUnitKind.bundle,
          fixedPriceEgp: 7,
          labelAr: 'ربطة كزبرة',
        ),
      ),
      'ربطة كزبرة',
    );
  });
}
