import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

/// 911: the customer wallet is closed. Paying from it is off at checkout, the
/// wallet screen and the top-up screen are gone, and the profile no longer
/// offers the wallet. That leaves one thing the customer must still be told,
/// and it is now the only payment instruction in the app: you hand cash to
/// the captain when the order arrives.
///
/// These assertions guard the words, not the layout. The copy is what the
/// owner asked for - plain Egyptian Arabic, understandable read once, naming
/// the captain and the cash - and it must never drift back to wallet
/// language the customer can no longer act on.
void main() {
  group('the Arabic payment instruction', () {
    final ar = AppLocalizationsAr();
    final copies = <String, String>{
      'checkout, with the amount': ar.payCaptainCashHint('75 ج.م'),
      'order placed': ar.payCaptainCashReminder,
    };

    test('names the captain and the cash', () {
      for (final entry in copies.entries) {
        expect(entry.value, contains('كابتن'), reason: entry.key);
        expect(entry.value, contains('كاش'), reason: entry.key);
      }
    });

    test('says when the money is handed over', () {
      for (final entry in copies.entries) {
        expect(entry.value, contains('يوصلك'), reason: entry.key);
      }
    });

    test('never sends the customer to a wallet', () {
      for (final entry in copies.entries) {
        expect(entry.value, isNot(contains('محفظة')), reason: entry.key);
        expect(entry.value, isNot(contains('رصيد')), reason: entry.key);
        expect(entry.value, isNot(contains('شحن')), reason: entry.key);
      }
    });

    test('the checkout line carries the amount it is given', () {
      expect(ar.payCaptainCashHint('75 ج.م'), contains('75'));
      expect(ar.payCaptainCashHint('120.5 ج.م'), contains('120.5'));
    });
  });

  group('the English payment instruction', () {
    final en = AppLocalizationsEn();

    test('says the same thing', () {
      expect(en.payCaptainCashHint('75 EGP'), contains('75 EGP'));
      expect(en.payCaptainCashHint('75 EGP'), contains('cash'));
      expect(en.payCaptainCashHint('75 EGP'), contains('captain'));
      expect(en.payCaptainCashReminder, contains('cash'));
      expect(en.payCaptainCashReminder, contains('captain'));
    });

    test('never sends the customer to a wallet', () {
      for (final text in [
        en.payCaptainCashHint('75 EGP'),
        en.payCaptainCashReminder,
      ]) {
        expect(text.toLowerCase(), isNot(contains('wallet')));
        expect(text.toLowerCase(), isNot(contains('balance')));
        expect(text.toLowerCase(), isNot(contains('top up')));
      }
    });
  });
}
