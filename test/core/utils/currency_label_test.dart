import 'package:delwaqty/core/utils/currency_label.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';

// The unit beside an amount is read, not parsed. The owner's rule: in an Arabic
// UI the currency is the word for the pound, and the ISO code appears nowhere a
// customer or a captain reads it. Admin ledger and pricing rows keep the code,
// and they do not call this.

void main() {
  final AppLocalizationsAr ar = AppLocalizationsAr();
  final AppLocalizationsEn en = AppLocalizationsEn();

  test('the app currency is the localized word, never the ISO code', () {
    expect(localizedCurrency(ar, 'EGP'), isNot('EGP'));
    expect(localizedCurrency(ar, 'EGP'), ar.currencySymbol);
    expect(localizedCurrency(en, 'EGP'), 'EGP');
  });

  test('a missing code is the app currency, not a blank beside an amount', () {
    expect(localizedCurrency(ar, null), ar.currencySymbol);
    expect(localizedCurrency(ar, ''), ar.currencySymbol);
    expect(localizedCurrency(ar, '   '), ar.currencySymbol);
  });

  test('a currency this app has no word for keeps its code', () {
    expect(localizedCurrency(ar, 'SAR'), 'SAR');
    expect(localizedCurrency(ar, ' sar '), 'SAR');
  });
}
