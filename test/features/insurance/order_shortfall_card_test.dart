import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/insurance/data/insurance_api.dart';
import 'package:delwaqty/features/insurance/presentation/widgets/order_shortfall_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// What `merchant_accept_order_shortfall` answers while the platform switch is
/// off: ok true, and a flag that means nothing was accepted.
const Map<String, dynamic> disabled = {'ok': true, 'insurance_disabled': true};

/// What `order_insurance_cover` answers for a cash order whose captain covers
/// part of it, so the card renders and offers the button.
const Map<String, dynamic> cover = {
  'ok': true,
  'applies': true,
  'goods': 100,
  'covered': 60,
  'shortfall': 40,
  'accepted': false,
};

Widget app(InsuranceApi api, Widget home) => ProviderScope(
  overrides: [insuranceApiProvider.overrideWithValue(api)],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme(),
    home: Scaffold(body: home),
  ),
);

void main() {
  test('the disabled answer is a refusal, not an acceptance', () async {
    final api = InsuranceApi(call: (name, params) async => disabled);
    await expectLater(
      api.acceptOrderShortfall('o1'),
      throwsA(
        isA<InsuranceException>().having(
          (e) => e.code,
          'code',
          'INSURANCE_DISABLED',
        ),
      ),
    );
  });

  test('a recorded acceptance is still a success', () async {
    final api = InsuranceApi(
      call: (name, params) async => {
        'ok': true,
        'goods': 100,
        'covered': 60,
        'shortfall': 40,
      },
    );
    await expectLater(api.acceptOrderShortfall('o1'), completes);
  });

  testWidgets('the card shows the refusal when the switch is off', (
    tester,
  ) async {
    final calls = <String>[];
    final api = InsuranceApi(
      call: (name, params) async {
        calls.add(name);
        return name == 'order_insurance_cover' ? cover : disabled;
      },
    );

    await tester.pumpWidget(app(api, const OrderShortfallCard(orderId: 'o1')));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(OrderShortfallCard)),
    );
    final accept = find.widgetWithText(
      FilledButton,
      l10n.insAcceptAndCarryTheDifference,
    );
    expect(accept, findsOneWidget);

    await tester.tap(accept);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(calls, contains('merchant_accept_order_shortfall'));
    expect(find.text(l10n.insInsuranceIsStoppedRightNow), findsOneWidget);
    expect(find.text(l10n.insAcceptedTheShortfallIsOn), findsNothing);
  });
}
