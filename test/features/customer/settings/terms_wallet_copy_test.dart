import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Terms section 4 offered payment "from your Delwaqty wallet balance"
/// while checkout draws one cash tile and nothing in the app can spend a
/// balance — the same false promise the help center's ordering answer was
/// corrected for. The section names cash only until the wallet debit
/// lands; the wallet sentence returns in the change that flips
/// kWalletTopUpEnabled (see wallet_flags.dart).
void main() {
  test('terms section 4 offers cash only, in both locales', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(en.tosSection4Body, contains('in cash to the delivery courier'));
    expect(en.tosSection4Body, isNot(contains('wallet balance')));

    final ar = lookupAppLocalizations(const Locale('ar'));
    expect(ar.tosSection4Body, contains('نقداً للمندوب عند التوصيل'));
    expect(ar.tosSection4Body, isNot(contains('محفظة')));
  });
}
