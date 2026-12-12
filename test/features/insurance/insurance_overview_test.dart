import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

void main() {
  test('insurance-off refusal codes use the existing stopped copy', () {
    final l10n = AppLocalizationsEn();
    for (final code in ['MERCHANT_INSURANCE_OFF', 'CAPTAIN_INSURANCE_OFF']) {
      expect(
        insuranceErrorText(l10n, InsuranceException(code)),
        l10n.insInsuranceIsStoppedRightNow,
      );
    }
  });

  test('overview reads server numbers without recomputing', () {
    final o = InsuranceOverview({
      'enabled': false,
      'visible': true,
      'balance': 700,
      'available': 400,
      'reserved': 300,
      'minimum': 500,
      'below_minimum': false,
    });
    expect(o.enabled, isFalse);
    expect(o.visible, isTrue);
    expect(o.available, 400);
    expect(o.reserved, 300);
    expect(o.uncovered, isEmpty);
  });

  test('off with empty balance is not visible', () {
    final o = InsuranceOverview({'enabled': false, 'visible': false});
    expect(o.visible, isFalse);
    expect(o.balance, 0);
  });

  test('requestSettlement raises the server code', () async {
    final api = InsuranceApi(
      call: (name, params) async => {'ok': false, 'code': 'NO_BALANCE'},
      userId: () => 'u',
    );
    expect(
      api.requestSettlement(at: DateTime.now(), account: '01000000000'),
      throwsA(isA<InsuranceException>()),
    );
  });

  test('order cover parses acceptance', () async {
    final api = InsuranceApi(
      call: (name, params) async => {
        'ok': true,
        'applies': true,
        'goods': 900,
        'covered': 500,
        'shortfall': 400,
        'accepted': true,
      },
      userId: () => 'u',
    );
    final c = await api.orderCover('o1');
    expect(c.shortfall, 400);
    expect(c.accepted, isTrue);
  });
}
