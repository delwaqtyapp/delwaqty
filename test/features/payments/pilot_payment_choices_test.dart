import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('checkout offers only the launch payment rail', () {
    final source = File(
      'lib/features/customer/commerce/presentation/pages/checkout_page.dart',
    ).readAsStringSync();
    // The payment selector gates each tile on `_paymentMethod == '<method>'`.
    // The launch rail is cash collected by the courier; InstaPay and Vodafone
    // Cash are gone. The wallet tile joins this list only with the wallet
    // debit migration (623), never before it.
    final choices = RegExp("_paymentMethod == '([^']+)'")
        .allMatches(source)
        .map((match) => match.group(1))
        .toList();
    expect(choices, ['cash']);
    expect(source, isNot(contains("_paymentMethod == 'card'")));
    expect(source, isNot(contains("_paymentMethod == 'wallet'")));
  });

  test('wallet top-up does not advertise card or wallet payment', () {
    final source = File(
      'lib/features/customer/wallet/presentation/pages/wallet_topup_page.dart',
    ).readAsStringSync();
    expect(source, isNot(contains("_selectedMethod = 'card'")));
    expect(source, isNot(contains("_selectedMethod = 'wallet'")));
    for (final method in ['cash', 'instapay', 'vodafone_cash']) {
      expect(source, contains("_selectedMethod = '$method'"));
    }
  });
}
