// Render-only goldens for the supply-wallet receipts card.
//
// Two images, because the interesting failure is not the happy path: the
// second one pumps the states where the server withheld something, and what it
// pins is that a withheld figure renders as a dash and never as 0.
//
// The fixture's `as_of` is 2026-03-05 06:30Z, and the footer draws it as
// "05/03" because that is the day in Cairo (+02:00) - 08:30 local. The date
// prefix in the pinned image is therefore a fixture artefact, not the shape of
// the string: the screen shows whatever day the server's instant falls on in
// the merchant's timezone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/supply_receipts_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../helpers/golden_harness.dart';

Map<String, dynamic> _row({
  required String method,
  num? amount,
  String currency = 'EGP',
  String? ref,
  String? orderId,
  String source = 'cash_handover',
  String? payer,
  String? settledVia,
  num? deliveryFee,
  String at = '2026-03-05T05:40:00+00:00',
}) => {
  'method': method,
  'amount': amount,
  'currency': currency,
  'order_ref': ref,
  'order_id': orderId,
  'occurred_at': at,
  'source': source,
  'settled_via': settledVia,
  'shortfall': null,
  'delivery_fee': deliveryFee,
  'payer_name': payer,
};

/// The mockup's own day: a captain handover, a direct transfer and a sale
/// across the counter.
final _happy = {
  'ok': true,
  'merchant_id': 'shop',
  'from': '2026-03-05',
  'to': '2026-03-05',
  'count': 3,
  'total': 1250,
  'fee_total': 15,
  'currency': 'EGP',
  'receipts': [
    _row(
      method: 'cash',
      amount: 450,
      ref: 'ABCD1024',
      orderId: 'o-1',
      payer: 'أحمد محمود',
      settledVia: 'handoff_confirmed',
    ),
    _row(
      method: 'vodafone_cash',
      amount: 300,
      ref: 'ABCD1021',
      orderId: 'o-2',
      source: 'direct_payment',
      deliveryFee: 15,
      at: '2026-03-05T04:15:00+00:00',
    ),
    _row(
      method: 'instapay',
      amount: 500,
      ref: '9F3A1C2B',
      orderId: 's-88',
      source: 'pos_sale',
      at: '2026-03-05T02:30:00+00:00',
    ),
  ],
  'totals': [
    {
      'method': 'cash',
      'currency': 'EGP',
      'amount': 450,
      'count': 1,
      'fee': null,
    },
    {
      'method': 'instapay',
      'currency': 'EGP',
      'amount': 500,
      'count': 1,
      'fee': null,
    },
    {
      'method': 'vodafone_cash',
      'currency': 'EGP',
      'amount': 300,
      'count': 1,
      'fee': 15,
    },
  ],
  'as_of': '2026-03-05T06:30:00+00:00',
  'pending_total': 300,
  'pending': [
    {
      'order_ref': 'ABCD1027',
      'order_id': 'o-27',
      'payer_name': 'أحمد محمود',
      'collected_at': '2026-03-05T06:10:00+00:00',
      'amount': 180,
      'currency': 'EGP',
    },
    {
      'order_ref': 'ABCD1028',
      'order_id': 'o-28',
      'payer_name': 'محمد سيد',
      'collected_at': '2026-03-05T06:45:00+00:00',
      'amount': 120,
      'currency': 'EGP',
    },
  ],
};

/// Every way the server withholds something: nothing in the range, a total it
/// refuses because two currencies are mixed, a method it cannot prove, and an
/// amount it could not give.
final _nulls = {
  'ok': true,
  'count': 2,
  'total': null,
  'fee_total': null,
  'currency': null,
  'receipts': [
    _row(
      method: 'unknown',
      amount: 90,
      ref: '9F3A1C2B',
      orderId: 's-90',
      source: 'pos_sale',
      at: '2026-03-05T03:10:00+00:00',
    ),
    _row(
      method: 'cash',
      amount: null,
      currency: 'USD',
      ref: 'ABCD0999',
      orderId: 'o-9',
      payer: 'محمد سيد',
      settledVia: 'stop_remittance',
      at: '2026-03-04T21:00:00+00:00',
    ),
  ],
  'totals': [
    {
      'method': 'cash',
      'currency': 'USD',
      'amount': null,
      'count': 1,
      'fee': null,
    },
    {
      'method': 'unknown',
      'currency': 'EGP',
      'amount': 90,
      'count': 1,
      'fee': null,
    },
  ],
  'as_of': '2026-03-05T06:30:00+00:00',
};

final _empty = {
  'ok': true,
  'count': 0,
  'total': null,
  'fee_total': null,
  'currency': null,
  'receipts': <Map<String, dynamic>>[],
  'totals': <Map<String, dynamic>>[],
  'as_of': '2026-03-05T06:30:00+00:00',
};

ThemeData _theme({required bool dark}) => dark
    ? AppTheme.darkTheme(fontFamily: 'Cairo')
    : AppTheme.lightTheme(fontFamily: 'Cairo');

Widget _wrap(Widget child, {bool dark = false, double textScale = 1}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: _theme(dark: dark),
      builder: (context, widget) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: widget!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    );

Widget _card(Map<String, dynamic> json) => SupplyReceiptsCard(
  receipts: MerchantReceipts.fromJson(json),
  range: SupplyReceiptsRange.today,
  rowsRange: SupplyReceiptsRange.today,
  onRange: (_) {},
);

void main() {
  testWidgets('receipts: a day with three ways money arrived', (tester) async {
    await loadGoldenFonts(cairoWeights: const [400, 600, 700]);
    setGoldenViewport(tester);
    await tester.pumpWidget(_wrap(_card(_happy)));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/supply_receipts_happy_ar.png'),
    );
  });

  testWidgets('receipts: a withheld amount says so, never a dash or a zero', (
    tester,
  ) async {
    await loadGoldenFonts(cairoWeights: const [400, 600, 700]);
    setGoldenViewport(tester);
    await tester.pumpWidget(_wrap(_card(_nulls)));
    await tester.pumpAndSettle();

    // Two places withhold a figure on this range: the row whose amount the
    // server could not give, and the total it refuses because the currencies
    // are mixed. Both say not specified. A dash in either place reads as "this
    // field is not for numbers", which is a different and wrong sentence.
    final l10n = AppLocalizations.of(
      tester.element(find.byType(SupplyReceiptsCard)),
    );
    final unspecified = tester
        .widgetList<Text>(find.text(l10n.supplyReceiptsAmountUnspecified))
        .toList(growable: false);
    expect(unspecified, hasLength(2));
    expect(
      unspecified.every((t) => !RegExp(r'\d').hasMatch(t.data ?? '')),
      isTrue,
      reason: 'a figure the server withheld must not be shown as a number',
    );
    expect(find.text('—'), findsNothing);
    // The amount the server did give is still printed.
    expect(
      find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').contains('90.00'),
      ),
      findsOneWidget,
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/supply_receipts_nulls_ar.png'),
    );
  });

  testWidgets('receipts: an empty range says so instead of showing 0', (
    tester,
  ) async {
    await loadGoldenFonts(cairoWeights: const [400, 600, 700]);
    setGoldenViewport(tester);
    await tester.pumpWidget(_wrap(_card(_empty)));
    await tester.pumpAndSettle();
    // An empty range keeps the dash: there is nothing to total, so there is no
    // withheld figure to name. Only a range that holds receipts and no total
    // gets the label.
    final l10n = AppLocalizations.of(
      tester.element(find.byType(SupplyReceiptsCard)),
    );
    expect(find.text(l10n.supplyReceiptsAmountUnspecified), findsNothing);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/supply_receipts_empty_ar.png'),
    );
  });
  // The row that collapsed: at 2x on a 320dp screen the amount used to take the
  // line and leave the title a few points, so "InstaPay" painted as a column of
  // letters and the meta line ran off the card. This render is the witness: if
  // the amount stops being bounded, or the row stops stacking at large text,
  // this image changes and the overflow fails the test.
  testWidgets('receipts: 320dp at 2x, where the row used to collapse', (
    tester,
  ) async {
    await loadGoldenFonts(cairoWeights: const [400, 600, 700]);
    setGoldenViewport(tester, size: const Size(320, 1200));
    await tester.pumpWidget(_wrap(_card(_happy), textScale: 2));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/supply_receipts_happy_ar_2x_320.png'),
    );
  });

  test('a receipt at 23:00 reads 23:00, with no am/pm marker', () {
    // 21:00Z is 23:00 in Cairo, and the mockup writes 05:40 with no suffix. A
    // day-period marker on a 24-hour clock is how 11pm reads as 11am.
    final at = DateTime.utc(2026, 3, 4, 21);
    final text = supplyReceiptsClock(at, now: at);
    expect(text, '23:00');
    expect(text.contains('ص'), isFalse);
    expect(text.contains('م'), isFalse);
    // Another day keeps its date in front of the clock.
    expect(
      supplyReceiptsClock(DateTime.utc(2026, 3, 5, 3, 10), now: at),
      '05/03 05:10',
    );
  });
  testWidgets('while a new range is being read the figure is a dash, not the '
      'previous range\'s number', (tester) async {
    // No font loading here on purpose: this asserts which widgets exist, not
    // what they look like, and loadGoldenFonts leaves a system-font callback
    // that trips the teardown of a tree holding a running spinner.
    setGoldenViewport(tester);
    await tester.pumpWidget(
      _wrap(
        SupplyReceiptsCard(
          // The previous range's total is still in hand, and it must not be
          // shown under the tab the merchant has just tapped.
          receipts: MerchantReceipts.fromJson(_happy),
          range: SupplyReceiptsRange.month,
          rowsRange: SupplyReceiptsRange.today,
          onRange: (_) {},
          loading: true,
        ),
      ),
    );
    // One frame only: an indeterminate spinner never settles, so pumpAndSettle
    // would time out on the very state this test is about.
    await tester.pump();
    expect(find.textContaining('1,250'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('receipts: the same day in dark, because the shop uses it', (
    tester,
  ) async {
    await loadGoldenFonts(cairoWeights: const [400, 600, 700]);
    setGoldenViewport(tester);
    await tester.pumpWidget(_wrap(_card(_happy), dark: true));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/supply_receipts_happy_ar_dark.png'),
    );
  });
}
